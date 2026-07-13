Optional local service: FinRobot
=================================

This folder is a placeholder. If your organization has a local, offline
FinRobot executable it wants available to the underwriter's workstation,
place it here as:

  finrobot\finrobot.exe

run_http_with_finrobot.bat checks for this file and, if found, starts it
bound to 127.0.0.1:8765 before launching the Super Underwriter Offline AI
application. If the file is not present, the launcher continues without
it and only starts the local static file server for the HTML application.

The Super Underwriter Offline AI application itself does not call out to
FinRobot or any other network service - all document analysis in this
application runs as rule-based logic inside the browser.
