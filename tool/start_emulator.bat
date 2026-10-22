@echo off
rem Starts the Pixel_6 emulator with fixed public DNS servers.
rem
rem Without -dns-server the emulator copies the PC's DNS at boot. On a phone
rem hotspot that DNS stops answering inside the emulator, and the app's
rem splash shows "The connection timed out" although the PC is online.
rem Starting the emulator from VS Code / "flutter emulators --launch" cannot
rem pass this flag, so start it with this script instead.
start "" "C:\Android\Sdk\emulator\emulator.exe" -avd Pixel_6 -dns-server 8.8.8.8,1.1.1.1
