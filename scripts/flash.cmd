@echo off
setlocal EnableExtensions

set "SCRIPT_DIR=%~dp0"
if not defined BOOT_PART set "BOOT_PART=boot"
if not defined ROOT_PART set "ROOT_PART=userdata"
if not defined BOOT_IMG set "BOOT_IMG=%SCRIPT_DIR%boot.img"
if not defined ROOTFS_IMG set "ROOTFS_IMG=%SCRIPT_DIR%lmde-pipa-rootfs.img"

where fastboot >nul 2>&1 || (echo ERROR: fastboot not found. & pause & exit /b 1)
fastboot getvar product 2>&1 | findstr /i pipa >nul || (echo ERROR: Device is not pipa. & pause & exit /b 1)

if /i "%~1"=="test" (
    fastboot boot "%BOOT_IMG%" || (pause & exit /b 1)
    pause & exit /b 0
)

if not exist "%ROOTFS_IMG%" (
    echo ERROR: Missing "%ROOTFS_IMG%". Merge parts and decompress .zst first.
    pause & exit /b 1
)

echo Flashing "%BOOT_IMG%" -^> %BOOT_PART% and "%ROOTFS_IMG%" -^> %ROOT_PART% ^(WIPES %ROOT_PART%!^)
set /p "CONFIRM=Type YES to flash: "
if not "%CONFIRM%"=="YES" (echo Aborted. & pause & exit /b 0)

fastboot flash "%BOOT_PART%" "%BOOT_IMG%" || (pause & exit /b 1)
fastboot flash "%ROOT_PART%" "%ROOTFS_IMG%" || (pause & exit /b 1)
fastboot reboot || (pause & exit /b 1)
pause
