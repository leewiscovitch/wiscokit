# ~/.bashrc of a fixture: another tool's blocks around and in the middle
case $- in
    *i*) ;;
      *) return;;
esac
HISTCONTROL=ignoreboth   # two spaces, a tab:	kept as they are

# BEGIN ANSIBLE MANAGED BLOCK shell history
export HISTSIZE=100000
# END ANSIBLE MANAGED BLOCK shell history

# >>> conda initialize >>>
# (a conda-style block, left alone)
# <<< conda initialize <<<
alias ll='ls -alF'
