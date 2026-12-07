@echo off
rem Repairs DNS inside the RUNNING emulator, without a reboot.
rem
rem The emulator copies the PC's DNS when it boots and never updates it. After
rem the PC switches network (home Wi-Fi <-> phone hotspot) name lookups inside
rem the emulator hang, and the app's splash shows "The connection timed out"
rem although the PC is online. A fixed public DNS (start_emulator.bat) does not
rem always help: some hotspots block 8.8.8.8.
rem
rem This points the emulator's DNS (10.0.2.3) at the DNS server the PC is using
rem right now. Run it after every network switch, then tap Retry in the app.
rem The redirect is lost when the emulator reboots. Needs a userdebug/Google
rem APIs image (adb root); usage: fix_emulator_dns.bat [device-serial]
setlocal
set "SERIAL=%~1"
if "%SERIAL%"=="" set "SERIAL=emulator-5554"

for /f "usebackq delims=" %%D in (`powershell -NoProfile -Command ^
  "$r = Get-NetRoute -DestinationPrefix 0.0.0.0/0 | Sort-Object RouteMetric | Select-Object -First 1;" ^
  "(Get-DnsClientServerAddress -InterfaceIndex $r.ifIndex -AddressFamily IPv4).ServerAddresses | Select-Object -First 1"`) do set "DNS=%%D"

if "%DNS%"=="" (
  echo Could not find the PC's IPv4 DNS server. Is the PC online?
  exit /b 1
)
echo PC DNS server: %DNS%

adb -s %SERIAL% root >nul
adb -s %SERIAL% wait-for-device

rem Drop every earlier redirect of 10.0.2.3, then add the new one.
adb -s %SERIAL% shell "iptables -t nat -S OUTPUT | grep 10.0.2.3/32 | sed 's/^-A /-t nat -D /' | while read r; do iptables $r; done"
adb -s %SERIAL% shell "for p in udp tcp; do iptables -t nat -I OUTPUT -p $p -d 10.0.2.3 --dport 53 -j DNAT --to-destination %DNS%:53; done"

rem Private DNS (DNS-over-TLS, port 853) to 10.0.2.3 bypasses the port-53
rem redirect above, so turn it off.
adb -s %SERIAL% shell "settings put global private_dns_mode off"

adb -s %SERIAL% shell "timeout 10 ping -c 1 -W 3 eyye24.com" | findstr /c:"PING" >nul
if errorlevel 1 (
  echo DNS still not working in the emulator. Cold boot it with start_emulator.bat.
  exit /b 1
)
echo Emulator DNS fixed. Tap Retry in the app.
