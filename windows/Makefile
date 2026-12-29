CC=cl.exe
CFLAGS=/nologo /c /TC /std:c17 /utf-8 /O2 /MT /W3 /Gy /Gw /D_WIN32_WINNT=0x0A00 /DWINVER=0x0A00 /Isrc /Ivendor
OBJECTS=build\main.obj build\graphics.obj build\desktop.obj build\model.obj build\capture.obj build\voice.obj build\core.obj build\cJSON.obj
LIBS=user32.lib gdi32.lib shell32.lib ole32.lib oleaut32.lib advapi32.lib crypt32.lib winhttp.lib d3d11.lib d2d1.lib dwrite.lib uuid.lib windowscodecs.lib

all: build\Skyfall.exe

build\Skyfall.exe: $(OBJECTS) build\skyfall.res
	link.exe /nologo /OUT:$@ /MACHINE:X64 /SUBSYSTEM:WINDOWS /MANIFEST:NO /OPT:REF /OPT:ICF /DYNAMICBASE /NXCOMPAT $(OBJECTS) build\skyfall.res $(LIBS)
	@echo Built build\Skyfall.exe

build\capture.obj: src\capture.c src\core.h src\sky.h vendor\cJSON.h
	$(CC) $(CFLAGS) /D_CRT_SECURE_NO_WARNINGS /Fo$@ src\capture.c

build\core.obj: src\core.c src\core.h src\sky.h vendor\cJSON.h
	$(CC) $(CFLAGS) /D_CRT_SECURE_NO_WARNINGS /Fo$@ src\core.c

build\desktop.obj: src\desktop.c src\core.h src\sky.h vendor\cJSON.h
	$(CC) $(CFLAGS) /D_CRT_SECURE_NO_WARNINGS /Fo$@ src\desktop.c

build\graphics.obj: src\graphics.c src\core.h src\sky.h vendor\cJSON.h
	$(CC) $(CFLAGS) /D_CRT_SECURE_NO_WARNINGS /Fo$@ src\graphics.c

build\main.obj: src\main.c src\core.h src\sky.h vendor\cJSON.h
	$(CC) $(CFLAGS) /D_CRT_SECURE_NO_WARNINGS /Fo$@ src\main.c

build\model.obj: src\model.c src\core.h src\sky.h vendor\cJSON.h
	$(CC) $(CFLAGS) /D_CRT_SECURE_NO_WARNINGS /Fo$@ src\model.c

build\voice.obj: src\voice.c src\core.h src\sky.h vendor\cJSON.h
	$(CC) $(CFLAGS) /D_CRT_SECURE_NO_WARNINGS /Fo$@ src\voice.c

build\cJSON.obj: vendor\cJSON.c
	$(CC) $(CFLAGS) /D_CRT_SECURE_NO_WARNINGS /Fo$@ vendor\cJSON.c

build\skyfall.res: skyfall.rc assets\skyfall.ico assets\skyfall.manifest
	rc.exe /nologo /fo $@ skyfall.rc

test: build\commands.exe
	build\commands.exe

build\commands.exe: tests\commands.c build\core.obj build\cJSON.obj
	$(CC) $(CFLAGS) /Fobuild\commands.obj tests\commands.c
	link.exe /nologo /OUT:$@ /SUBSYSTEM:CONSOLE build\commands.obj build\core.obj build\cJSON.obj

clean:
	@if exist build\*.obj del /q build\*.obj
	@if exist build\skyfall.res del /q build\skyfall.res
	@if exist build\Skyfall.exe del /q build\Skyfall.exe
	@if exist build\commands.exe del /q build\commands.exe
