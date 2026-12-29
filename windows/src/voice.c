#include "sky.h"
#include <initguid.h>
#include <sapi.h>
static ISpRecognizer *recognizer;
static ISpRecoContext *context;
static ISpRecoGrammar *grammar;
static ISpVoice *speaker;
void voice_stop(void) {
    if (grammar)
        ISpRecoGrammar_SetDictationState(grammar, SPRS_INACTIVE);
    if (recognizer)
        ISpRecognizer_SetRecoState(recognizer, SPRST_INACTIVE);
    DROP(grammar);
    DROP(context);
    DROP(recognizer);
}
BOOL voice_start(HWND w) {
    voice_stop();
    if (speaker)
        ISpVoice_Speak(speaker, NULL, SPF_PURGEBEFORESPEAK | SPF_ASYNC, NULL);
    ISpAudio *mic = NULL;
    ULONGLONG interest = SPFEI(SPEI_RECOGNITION);
    BOOL ok = SUCCEEDED(CoCreateInstance(&CLSID_SpInprocRecognizer, NULL, CLSCTX_INPROC_SERVER,
                                         &IID_ISpRecognizer, (void **)&recognizer)) &&
              SUCCEEDED(CoCreateInstance(&CLSID_SpMMAudioIn, NULL, CLSCTX_INPROC_SERVER, &IID_ISpAudio,
                                         (void **)&mic)) &&
              SUCCEEDED(ISpRecognizer_SetInput(recognizer, (IUnknown *)mic, TRUE)) &&
              SUCCEEDED(ISpRecognizer_CreateRecoContext(recognizer, &context)) &&
              SUCCEEDED(ISpRecoContext_SetNotifyWindowMessage(context, w, WM_VOICE, 0, 0)) &&
              SUCCEEDED(ISpRecoContext_SetInterest(context, interest, interest)) &&
              SUCCEEDED(ISpRecoContext_CreateGrammar(context, 1, &grammar)) &&
              SUCCEEDED(ISpRecoGrammar_LoadDictation(grammar, NULL, SPLO_STATIC)) &&
              SUCCEEDED(ISpRecoGrammar_SetDictationState(grammar, SPRS_ACTIVE)) &&
              SUCCEEDED(ISpRecognizer_SetRecoState(recognizer, SPRST_ACTIVE));
    DROP(mic);
    if (!ok)
        voice_stop();
    return ok;
}
BOOL voice_text(wchar_t *out, int n) {
    SPEVENT ev;
    ULONG got = 0;
    while (context && ISpRecoContext_GetEvents(context, 1, &ev, &got) == S_OK && got) {
        BOOL ok = FALSE;
        if (ev.eEventId == SPEI_RECOGNITION && ev.lParam) {
            ISpRecoResult *r = (ISpRecoResult *)ev.lParam;
            LPWSTR text = NULL;
            if (SUCCEEDED(ISpRecoResult_GetText(r, 0, SP_GETWHOLEPHRASE, TRUE, &text, NULL)) && text &&
                *text && lstrlenW(text) < n) {
                lstrcpynW(out, text, n);
                ok = TRUE;
            }
            CoTaskMemFree(text);
        }
        if (ev.elParamType == SPET_LPARAM_IS_OBJECT || ev.elParamType == SPET_LPARAM_IS_TOKEN) {
            IUnknown *obj = (IUnknown *)ev.lParam;
            DROP(obj);
        } else if (ev.elParamType == SPET_LPARAM_IS_POINTER || ev.elParamType == SPET_LPARAM_IS_STRING)
            CoTaskMemFree((void *)ev.lParam);
        if (ok)
            return TRUE;
    }
    return FALSE;
}
void speak(const wchar_t *s) {
    if (!speaker)
        CoCreateInstance(&CLSID_SpVoice, NULL, CLSCTX_INPROC_SERVER, &IID_ISpVoice, (void **)&speaker);
    if (speaker)
        ISpVoice_Speak(speaker, s, SPF_ASYNC | SPF_PURGEBEFORESPEAK | SPF_IS_NOT_XML, NULL);
}
void speech_exit(void) {
    voice_stop();
    DROP(speaker);
}
