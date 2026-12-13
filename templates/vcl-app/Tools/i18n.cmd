@echo off
rem UI texts (Source\Lang\en.po) with mvrCommon tools\i18n.py, gettext style (_() literals and DFM texts).
rem   Tools\i18n.cmd update   add new texts, drop texts that no longer exist
rem   Tools\i18n.cmd check    exit code 1 on a missing translation or a non-constant _() argument
rem   Tools\i18n.cmd list     print the untranslated texts
python "%~dp0..\3thParty\mvrCommon\tools\i18n.py" %1 --root "%~dp0.." --src Source --po Source\Lang\en.po --name MyApp --code --dfm
