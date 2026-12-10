function greetings
    set -l shell_level 1
    if set -q SHLVL
        set shell_level $SHLVL
    end

    set -l host 'unknown'
    if type -q hostname
        set host (hostname)
    else if type -q uname
        set host (uname -n)
    end

    set -l cpu_count 'unknown'
    if type -q nproc
        set cpu_count (nproc)
    else if type -q getconf
        set cpu_count (getconf _NPROCESSORS_ONLN)
    end

    set_color --bold cyan
    printf 'Welcome, %s@%s\n' "$USER" "$host"
    set_color normal
    needrestart
    printf 'Fish SHLVL: %s | CPU: %s logical cores' "$shell_level" "$cpu_count"

    if type -q free
        set -l memory (free -h | awk 'NR == 2 { printf "%s/%s used", $3, $2 }')
        if test -n "$memory"
            printf ' | RAM: %s' "$memory"
        end
    end
    echo

    if type -q uptime
        printf 'Uptime: %s\n' (uptime -p)
    end
    if type -q df
        set -l disk (df -h / | awk 'NR == 2 { printf "%s/%s used (%s)", $3, $2, $5 }')
        if test -n "$disk"
            printf 'Root disk: %s\n' "$disk"
        end
    end
end

function fish_greeting
    greetings
end
