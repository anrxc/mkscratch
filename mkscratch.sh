#!/usr/bin/env bash

# mkscratch -- Setup the work scratchpad for the day, or for a long
#              term project management, or open any pre-existing ones
#              in your text editor. Written to automate the project
#              management system described in the book:
#              - Time Management for Systems Administrators
#                       by Thomas A. Limoncelli

# Copyright (C) 2011-2025 Adrian C. <anrxc sysphere org>

# Licensed under the Apache License, Version 2.0
#   http://www.apache.org/licenses/LICENSE-2.0


# Configuration
# - one of: runemacs, runemacsclient, runvim
editor="runemacs"

# - toggle PGP support
#   - https://www.gnu.org/software/emacs/manual/html_mono/epa.html
#   - https://www.vim.org/scripts/script.php?script_id=3645
usegpg=0
# - PGP key ID (0xKEYID or user@domain.tld)
gpgkey="0xD20A0618"

# - toggle Emacs/VIM GTK graphical interface
usegui=0
# - if encrypted volume is used for $HOME, `dirname $workdir`,
#   or $workdir abort when it's not mounted
useefs=0

# - desired file extension (org, txt, with .gpg appended
#   automatically if $usegpg > 0)
format="org"
# - desired main scratchpad name (with added extensions it will be
#   e.g. pad.org, pad.txt, pad.txt.gpg, notes.org, notes.txt,
#   notes.txt.gpg, notepad.org.gpg ...)
scratch="pad"
# - desired project management index document name (with added
#   extensions it will be e.g. project.org, project.txt,
#   project.org.gpg, project.txt.gpg, index.org.gpg ...)
project="project"
# - desired working directories for scratchpads and project management
workdir="${HOME}/work/pads"
projdir="${HOME}/work/projects"


# Emacs specific configuration
#emacsds="/tmp/emacs${UID}/server"
emacsds="/run/user/${UID}/emacs/server"

# VIM specific configuration
#GPG_TTY=`tty`
#export GPG_TTY


# Projects files header
head="\
#+TAGS: TICKET(s) MAIL(m) TEL(t)
#+TYP_TODO: TODO PROJECT TICKET WAITING MAYBE | DONE NOTE CANCEL FAIL
#+STARTUP: fold
#+STARTUP: hidestars\n"

# Describe the program when invoked without any arguments
help="\
Usage: mkscratch [-h] [-l] [-o] [-p] [scratch|project]\n
Options:
  -h, --help           show this help message and exit
  -l, --list           list of scratchpads or by query
  -o, --open           open the scratchpad for the day
  -p, --proj           manipulate projects scratchpads"


# Encrypted container sanity checks
if [ $useefs -gt 0 ]; then
    # - normally we mkdir -p the entire directory structure, but with
    #   encrypted volumes it could be $HOME that is encrypted, or it
    #   could be `dirname $HOME/$workdir`, or only $workdir, we don't
    #   want to guess and potentially leak plaintext into a so called
    #   "lower" directory, let the first-time user of mkscratch create
    #   $workdir and $projdir manually if they have encrypted containers
    if [ ! -r $workdir ]; then
        echo "::: encrypted container is not mounted, aborting"
        exit 1
    fi
fi

# GPG sanity checks
if [ $usegpg -gt 0 ] && [ -z "$(command -v gpg)"  ]; then
    echo "::: GPG is not installed, aborting"
    exit 1
fi

if [ $usegpg -gt 0 ] && [ -z "$gpgkey"  ]; then
    echo "::: GPG key not declared, aborting"
    exit 1
fi


# Split the current date
eval `date "+day=%d; month=%m; year=%Y"`

# Starting and using Emacs client
function runemacsclient() {
    # Semi-reliable test if emacs is running, some versions were known
    # to leave the socket in place on exit, but OK in v23.2
    if [ ! -S "$emacsds" ]; then
        echo "::: emacs daemon was not found, starting"
        emacs --daemon 2>/dev/null

        while [ ! -S "$emacsds" ]; do
            echo "::: waiting for the emacs daemon to start, C-c to exit"
            sleep 1
        done
    fi

    if [ $usegui -gt 0 ]; then
        # Try to determine the Emacs display to learn if a new frame
        # should be opened, if we started the daemon then most likely
        # true, but also true after an X (re)start
        display="\"${DISPLAY}\""
        edisplay=`emacsclient --eval "(x-display-list)"`

        if [ "$edisplay" != "($display)" ]; then
            create="--create-frame"
        fi

        emacsclient --socket-name=$emacsds -n $create "$1"
    else
        emacsclient --socket-name=$emacsds -nw "$1"
    fi

    exit 0
}

# Starting and using Emacs
function runemacs() {
    if [ $usegui -gt 0 ]; then
        emacs "$1"
    else
        emacs -nw "$1"
    fi

    exit 0
}

# Starting and using VIM
function runvim() {
    if [ $usegui -gt 0 ]; then
        gvim "$1"
    else
        vim "$1"
    fi

    exit 0
}

# Determining scratchpad file name
function setscratch() {
    if [ $usegpg -gt 0 ]; then
        _format="${format}.gpg"
    else
        _format="${format}"
    fi

    if [ ! -r "$workdir" ]; then
        echo ":: scratchpad directory $workdir was not found, creating"
        # For first time usage (without encrypted volumes), and for
        # testing revisions in other dirs
        mkdir -p $workdir
    fi

    if [ "$month" = "01" ]; then
        year=`echo $year-1 | bc`
        if [ ! -r ${workdir}/${year} ]; then
            # That's 300 pads per year, we don't want to create a mess
            echo ":: entered a new year, archiving scratchpads for $year"

            mkdir -p ${workdir}/${year}
            mv ${workdir}/*.${format}     "${workdir}/${year}/"  2>/dev/null
            mv ${workdir}/*.${format}.gpg "${workdir}/${year}/"  2>/dev/null
        fi
    fi

    if [ "$1" ]; then
        if [ -r "${workdir}/${1}.${_format}" ]; then
            # Argument was provided to open we either want to revisit a pad,
            echo ":: scratchpad ${1}.${_format} found, opening in editor"
            file="${workdir}/${1}.${_format}"
        else
            # ...or we want to schedule something in advance, even months ahead
            echo ":: scratchpad ${1}.${_format} was not found, creating in advance"
            # When $cycle is declared we want to do some PGP specific extension handling later
            #file="${workdir}/${1}.${_format}"
            file="${workdir}/${1}"
            cycle="false"
        fi
    else
        if [ -r "${workdir}/${month}-${day}.${_format}" ]; then
            echo ":: scratchpad ${month}-${day}.${_format} found, opening in editor"
            # Editor could be closed or X killed, quick re-open
            file="${HOME}/${scratch}.${_format}"
        else
            echo ":: scratchpad for today set to ${month}-${day}.${_format}, opening"
            # When $cycle is declared we want to do some PGP specific extension handling later
            #file="${workdir}/${month}-${day}.${_format}"
            file="${workdir}/${month}-${day}"
            cycle="true"
        fi
        # Always set the link, override existing ones
        ln -fs "${workdir}/${month}-${day}.${_format}" "${HOME}/${scratch}.${_format}"
    fi
}


case "$1" in
  "-l"|"--list")
      if [ $usegpg -gt 0 ]; then
          _format="${format}.gpg"
      else
          _format="${format}"
      fi

      # Query scratcphads by month (and day), default to listing all
      echo ":: scratchpad list for $workdir [${2}]"
      slist=`ls -1r ${workdir}/${2}*.${format} ${workdir}/${2}*.${format}.gpg 2>/dev/null`

      #if [ $? -gt 0 ]; then
      #    exit 1
      #else
      echo "$slist" | awk -F "/" '{gsub(/.'"${_format}"'/,"");print "\033[0;36m" $NF "\033[0m"}'
      exit 0
      #fi
  ;;
  "-o"|"--open")
      # Set the umask before creating any files, then
      # call setscratch to assign the 'file' variable
      umask 077
      setscratch "$2"

      if [ -n "$file" ]; then
          if [ -n "$cycle" ]; then
              if [ $usegpg -gt 0 ]; then
                  _format="${format}.gpg"

                  # When an cleartext file exists and $usegpg > 1 additional checks could
                  # be performed and warn the user of the potential data leak then abort,
                  # but now we just shred the cleartext silently and ignore the discrepancy

                  # Touch the files to enforce the umask
                  touch ${file}.${format} ${file}.${_format}
                  # Setup the header before encrypting the file, then encrypt it
                  echo -e "$head" > ${file}.${format}
                  gpg --encrypt --recipient $gpgkey --output - ${file}.${format} >${file}.${_format}
                  # Cleanup
                  shred -uz ${file}.${format}
              else
                  _format="${format}"
                  touch $file.${_format}
                  echo -e "$head" > ${file}.${_format}
              fi

              if [[ "$cycle" == "true" ]]; then
                  file="${HOME}/${scratch}.${_format}"
              else
                  file="${file}.${_format}"
              fi
          fi
          $editor "$file"
      fi
  ;;
  "-p"|"--proj")
      if [ $usegpg -gt 0 ]; then
          _format="${format}.gpg"
      else
          _format="${format}"
      fi

      if [ -z "$2" ]; then
          # Fallback to listing all projects
          echo ":: projects list for $projdir"
          ls -1 --color=always $projdir 2>/dev/null
          exit 0
      elif [ -r "${projdir}/${2}/${project}.${_format}" ]; then
          echo "::: project $2 found, opening in editor"
          $editor "${projdir}/${2}/${project}.${_format}"
      fi

      echo ":: project management set to ${2}/${project}.${_format}, creating"
      mkdir -p ${projdir}/${2}

      if [ $usegpg -gt 0 ]; then
          # Set the umask before creating any files, then
          # touch the project scratch to enforce the umask
          umask 077
          touch ${projdir}/${2}/${project}.${format} ${projdir}/${2}/${project}.${_format}
          # Setup the header before encrypting the file, then encrypt it
          echo -e "$head" > ${projdir}/${2}/${project}.${format}
          gpg --encrypt --recipient $gpgkey --output - ${projdir}/${2}/${project}.${format} >${projdir}/${2}/${project}.${_format}
          # Cleanup
          shred -uz ${projdir}/${2}/${project}.${format}

          $editor "$projdir/$2/$project.${_format}"
      else
          umask 077
          touch ${projdir}/${2}/${project}.${_format}
          echo -e "$head" > ${projdir}/${2}/${project}.${_format}

          $editor "${projdir}/${2}/${project}.${_format}"
      fi
  ;;
  *)
      echo -e "$help"
      exit 0
  ;;
esac
