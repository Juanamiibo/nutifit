@echo off
rem Opens the NutriFit Recipe Builder (no console window).
cd /d "%~dp0"
where pyw >nul 2>nul && (start "" pyw -3 recipe_builder.py %* & exit /b)
where pythonw >nul 2>nul && (start "" pythonw recipe_builder.py %* & exit /b)
echo No se encuentra Python. Instalalo desde https://www.python.org/downloads/ y vuelve a abrir este archivo.
pause
