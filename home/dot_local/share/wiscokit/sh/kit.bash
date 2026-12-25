# wiscokit's part of an interactive bash, loaded by the kit's block in ~/.bashrc (from home/dot_local/share/wiscokit/sh/kit.bash).
case $- in *i*) ;; *) return 0 ;; esac
if [ -n "${CLAUDECODE-}${CI-}${KIT_OFF-}" ]; then return 0; fi
