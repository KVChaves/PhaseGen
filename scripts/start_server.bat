@echo off
cd /d D:\Projetos\PhaseGen
call backend\venv\Scripts\activate.bat
start "" http://127.0.0.1:5000
python backend\src\dashboard_server.py
pause