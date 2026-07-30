@echo off
REM Double-click launcher for the offline SAE_Implementor bundle (Windows).
REM See docs/phase-8/USB-DISTRIBUTION.md for the full trainee instructions
REM in English and French. This file only needs to find a way to serve the
REM "site" folder on http://127.0.0.1 -- it prefers R (the mechanism
REM validated in the Phase 0 offline test), and falls back to Python if R is
REM not installed on this machine.

setlocal
cd /d "%~dp0"

where Rscript >nul 2>nul
if %ERRORLEVEL%==0 (
  echo Starting SAE_Implementor with R ...
  Rscript run_server.R
  goto :end
)

where python >nul 2>nul
if %ERRORLEVEL%==0 (
  echo R was not found. Falling back to Python's built-in server.
  echo R n'a pas ete trouve. Utilisation du serveur Python de secours.
  start "" http://127.0.0.1:7654/
  python -m http.server 7654 --directory "%~dp0..\site"
  goto :end
)

echo ============================================================
echo   ERROR / ERREUR
echo ============================================================
echo   Neither R nor Python was found on this computer, so the local
echo   application server could not be started.
echo.
echo   Ni R ni Python n'a ete trouve sur cet ordinateur ; le serveur
echo   local de l'application n'a pas pu demarrer.
echo.
echo   Ask the training coordinator or your IT support to install R
echo   (https://cran.r-project.org/) plus the httpuv package, or Python 3
echo   (https://www.python.org/), before the session. See
echo   USB-DISTRIBUTION.md for full instructions.
echo.
echo   Demandez au coordinateur de formation ou a votre support
echo   informatique d'installer R (https://cran.r-project.org/) ainsi que
echo   le package httpuv, ou Python 3 (https://www.python.org/), avant la
echo   session. Voir USB-DISTRIBUTION.md pour les instructions completes.
echo ============================================================
pause

:end
endlocal
