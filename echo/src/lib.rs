//! The WebRTC echo canceller (AEC3, in its Rust port sonora-aec3) behind four C functions. Everything else about
//! echo, such as when to use it and on which sound, is in swift/Sources/SkyfallVoice/EchoCanceller.swift.

use sonora_aec3::block::Block;
use sonora_aec3::block_processor::BlockProcessor;
use sonora_aec3::config::EchoCanceller3Config;

/// Samples in a block: 4 ms at 16 kHz.
const BLOCK: usize = 64;
const RATE: usize = 16_000;
/// AEC3 counts in 16-bit steps, Skyfall from -1 to 1.
const FULL_SCALE: f32 = 32_768.0;
/// Changes whenever a function below does.
const INTERFACE: u32 = 1;

pub struct Echo {
    processor: BlockProcessor,
    played: Block,
    /// The microphone going in, and coming out with the rest of the echo turned down.
    microphone: Block,
    /// The microphone less the echo the filter predicts.
    subtracted: Block,
    /// `subtracted` of the block before: the turned-down sound comes out one block later.
    waiting: [f32; BLOCK],
}

#[unsafe(no_mangle)]
pub extern "C" fn skyfall_echo_interface() -> u32 {
    INTERFACE
}

/// `room_blocks`: how much of the room's answer the filter covers, in blocks of 4 ms.
#[unsafe(no_mangle)]
pub extern "C" fn skyfall_echo_new(room_blocks: u32) -> *mut Echo {
    let mut config = EchoCanceller3Config::default();
    config.filter.refined.length_blocks = room_blocks as usize;
    config.filter.coarse.length_blocks = room_blocks as usize;
    config.filter.export_linear_aec_output = true;
    Box::into_raw(Box::new(Echo {
        processor: BlockProcessor::new(&config, RATE, 1, 1),
        played: Block::new(1, 1),
        microphone: Block::new(1, 1),
        subtracted: Block::new(1, 1),
        waiting: [0.0; BLOCK],
    }))
}

/// One block. Both outputs are one block behind the input.
///
/// # Safety
/// `echo` comes from `skyfall_echo_new`; the four others point to 64 floats each, the outputs apart from the inputs.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn skyfall_echo_process(
    echo: *mut Echo,
    microphone: *const f32,
    played: *const f32,
    subtracted: *mut f32,
    turned_down: *mut f32,
) {
    let (echo, microphone, played, subtracted, turned_down) = unsafe {
        (
            &mut *echo,
            std::slice::from_raw_parts(microphone, BLOCK),
            std::slice::from_raw_parts(played, BLOCK),
            std::slice::from_raw_parts_mut(subtracted, BLOCK),
            std::slice::from_raw_parts_mut(turned_down, BLOCK),
        )
    };
    let clipped = microphone.iter().any(|sample| sample.abs() >= 0.998);
    scale(played, echo.played.view_mut(0, 0), FULL_SCALE);
    scale(microphone, echo.microphone.view_mut(0, 0), FULL_SCALE);
    echo.processor.buffer_render(&echo.played);
    echo.processor.process_capture(false, clipped, Some(&mut echo.subtracted), &mut echo.microphone);
    subtracted.copy_from_slice(&echo.waiting);
    scale(echo.subtracted.view(0, 0), &mut echo.waiting, 1.0 / FULL_SCALE);
    scale(echo.microphone.view(0, 0), turned_down, 1.0 / FULL_SCALE);
}

/// # Safety
/// `echo` comes from `skyfall_echo_new` and is not used again.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn skyfall_echo_free(echo: *mut Echo) {
    drop(unsafe { Box::from_raw(echo) });
}

fn scale(from: &[f32], to: &mut [f32], by: f32) {
    for (to, from) in to.iter_mut().zip(from) {
        *to = from * by;
    }
}
