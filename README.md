# winwsuload

Windows "Send to -> My Web": upload files from Explorer to a web page in small pieces.

## Install

    powershell -ExecutionPolicy Bypass -File .\Install.ps1

## Use

Right-click a file, then Send to -> My Web (on Windows 11: Show more options first).
The upload key is asked once and saved in `C:\Tools\SendToWeb\key.txt`.

Files are stored on the server as 1, 2, 3 ... with the original extension
(the lowest number not already used).

The upload page address is set at the top of `SendToWeb.ps1`.
