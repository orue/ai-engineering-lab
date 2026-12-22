#!/usr/bin/env bats
# The library's settings files: .ai-engineering-lab.conf, .env and
# install-state, the stash a runtime removal leaves, and the runtime record.
#
# Single-quoted code runs later, in lib's shell, or is literal test data
# (SC2016). Each test sets its own variables in its own subshell (SC2030,
# SC2031).
# shellcheck disable=SC2016,SC2030,SC2031

load ../helpers

setup() { sandbox_setup; }

# ── Fixtures ──────────────────────────────────────────────────

# raw <file> <text> — write a file's exact contents (backslash escapes work).
raw() { mkdir -p "$(dirname "$1")"; printf '%b' "$2" > "$1"; }
contents() { cat "$1"; }

# ── Paths ─────────────────────────────────────────────────────

@test "the settings files default to their places under HOME" {
    run lib 'printf "%s\n" "$AI_ENGINEERING_LAB_CONF" "$AI_ENGINEERING_LAB_ENV_FILE" \
        "$AI_ENGINEERING_LAB_STATE_FILE" "$COMPOSE_DEPLOY_DIR" "$AI_ENGINEERING_LAB_IMAGE_PINS" \
        "$AI_ENGINEERING_LAB_SETTINGS_STASH" "$AI_ENGINEERING_LAB_SETTINGS_BACKUPS"'
    assert_success
    assert_output "$HOME/.config/containers/systemd/.ai-engineering-lab.conf
$HOME/.config/containers/systemd/.env
$HOME/.config/ai-engineering-lab/install-state
$HOME/.config/ai-engineering-lab/compose
$HOME/.config/ai-engineering-lab/image-pins
$HOME/.local/state/ai-engineering-lab/runtime-removal
$HOME/.local/state/ai-engineering-lab/settings-backups"
}

@test "the environment can move the files that allow it" {
    export AI_ENGINEERING_LAB_CONF=/x/conf AI_ENGINEERING_LAB_STATE_FILE=/x/state \
        COMPOSE_DEPLOY_DIR=/x/compose AI_ENGINEERING_LAB_IMAGE_PINS=/x/pins XDG_STATE_HOME=/x/xdg
    run lib 'printf "%s\n" "$AI_ENGINEERING_LAB_CONF" "$AI_ENGINEERING_LAB_STATE_FILE" \
        "$COMPOSE_DEPLOY_DIR" "$AI_ENGINEERING_LAB_IMAGE_PINS" "$AI_ENGINEERING_LAB_SETTINGS_STASH"'
    assert_output "/x/conf
/x/state
/x/compose
/x/pins
/x/xdg/ai-engineering-lab/runtime-removal"
}

@test "loading the library creates no settings files" {
    run lib true
    assert_success
    assert_equal "$(find "$HOME" -mindepth 1)" ""
}

# ── get_config_value ──────────────────────────────────────────

@test "get_config_value reads quoted and unquoted values" {
    write_conf 'QUOTED="a value"' 'PLAIN=single' 'EMPTY=""' 'BLANK='
    run lib 'get_config_value QUOTED; get_config_value PLAIN'
    assert_output "a value
single"
    run lib 'get_config_value EMPTY'
    assert_success
    assert_output ""
    run lib 'get_config_value BLANK'
    assert_success
    assert_output ""
}

@test "get_config_value keeps =, spaces, |, & and inner quotes" {
    write_conf 'KEY="a=b c|d&e \ "f" g"'
    run lib 'get_config_value KEY'
    assert_output 'a=b c|d&e \ "f" g'
}

@test "get_config_value takes the last of repeated keys" {
    write_conf 'KEY=first' 'KEY="second"'
    run lib 'get_config_value KEY'
    assert_output "second"
}

@test "get_config_value fails for a missing file or key" {
    run lib 'get_config_value KEY'
    assert_failure 1
    assert_output ""
    write_conf 'KEY_LONGER=1' 'OTHER_KEY=2' '# KEY=3' '  KEY=4'
    run lib 'get_config_value KEY'
    assert_failure 1
    assert_output ""
}

@test "reading a settings file never runs it" {
    write_conf 'KEY="$(touch ran-conf)"'
    write_env 'KEY=`touch ran-env`'
    cd "$HOME"
    run lib 'get_config_value KEY; get_env_value KEY'
    assert_success
    assert_output '$(touch ran-conf)
`touch ran-env`'
    [ ! -e "$HOME/ran-conf" ]
    [ ! -e "$HOME/ran-env" ]
}

# ── get_env_value ─────────────────────────────────────────────

@test "get_env_value strips one pair of double or single quotes" {
    write_env 'DOUBLE="a b"' "SINGLE='c d'" 'PLAIN=e f' 'EMPTY=' "INNER='a\"b'"
    run lib 'for k in DOUBLE SINGLE PLAIN INNER; do get_env_value $k; done'
    assert_output 'a b
c d
e f
a"b'
    run lib 'get_env_value EMPTY'
    assert_success
    assert_output ""
}

@test "get_env_value keeps a quote that belongs to the value" {
    write_env 'PASSWORD=abc"' "OTHER=\"ends in '\"" 'OPEN="abc' "OPEN_SINGLE='abc" \
        "MIXED=\"abc'" 'MIDDLE=a"b"c' 'LONE="' "LONE_SINGLE='" 'COMMENT="a" # c'
    run lib 'for k in PASSWORD OTHER OPEN OPEN_SINGLE MIXED MIDDLE LONE LONE_SINGLE COMMENT; do
        get_env_value $k; done'
    assert_success
    assert_output "abc\"
ends in '
\"abc
'abc
\"abc'
a\"b\"c
\"
'
\"a\" # c"
}

@test "get_env_value removes only the outer pair of quotes" {
    write_env 'TWICE=""x""' "NESTED='\"x\"'" 'PAIR=""' "PAIR_SINGLE=''"
    run lib 'for k in TWICE NESTED PAIR PAIR_SINGLE; do get_env_value $k; done'
    # The two empty values leave only newlines, which `run` trims.
    assert_output '"x"
"x"'
    run lib 'get_env_value PAIR; get_env_value PAIR_SINGLE; echo end'
    assert_output "

end"
}

@test "get_env_value reads a file with CRLF line ends" {
    raw "$(env_file)" 'QUOTED="a b"\r\nPLAIN=c\r\n'
    run lib 'get_env_value QUOTED; get_env_value PLAIN'
    assert_output "a b
c"
}

@test "get_env_value keeps =, |, &, \$ and backslashes in a password" {
    write_env 'PASSWORD=p=a|s&s$w\n#d'
    run lib 'get_env_value PASSWORD'
    assert_output 'p=a|s&s$w\n#d'
}

@test "get_env_value takes the last of repeated keys, ignoring comments" {
    write_env '# KEY=commented' 'KEY=first' 'KEY=second' '#KEY=third'
    run lib 'get_env_value KEY'
    assert_output "second"
}

@test "get_env_value fails for a missing file or key" {
    run lib 'get_env_value KEY'
    assert_failure 1
    write_env 'KEYS=1' '# KEY=2'
    run lib 'get_env_value KEY'
    assert_failure 1
    assert_output ""
}

@test "get_env_value reads .env, not the lab's config" {
    write_conf 'KEY=conf'
    run lib 'get_env_value KEY'
    assert_failure 1
    write_env 'KEY=env'
    run lib 'get_env_value KEY; get_config_value KEY'
    assert_output "env
conf"
}

# ── validate_env ──────────────────────────────────────────────

@test "validate_env never runs the file it reads" {
    write_env 'POSTGRES_USER=$(touch "$BATS_TEST_TMPDIR/ran1")' \
        'POSTGRES_DB=`touch "$BATS_TEST_TMPDIR/ran2"`' \
        'touch "$BATS_TEST_TMPDIR/ran3"'
    run lib 'validate_env "$HOME/.config/containers/systemd/.env"'
    assert_success
    [ ! -e "$BATS_TEST_TMPDIR/ran1" ]
    [ ! -e "$BATS_TEST_TMPDIR/ran2" ]
    [ ! -e "$BATS_TEST_TMPDIR/ran3" ]
}

@test "validate_env leaves no .env key set in the caller" {
    write_env 'POSTGRES_USER=x' 'AILAB_TEST_ONLY_KEY=1'
    run lib 'unset POSTGRES_USER AILAB_TEST_ONLY_KEY
        validate_env "$HOME/.config/containers/systemd/.env" >/dev/null
        [ -z "${AILAB_TEST_ONLY_KEY+x}" ] && [ -z "${POSTGRES_USER+x}" ] && echo clean'
    assert_success
    assert_output "clean"
}

@test "validate_env warns for an empty and for a missing required key" {
    write_env 'POSTGRES_USER=u' 'POSTGRES_PASSWORD=' 'POSTGRES_DB=d' \
        'PGADMIN_DEFAULT_PASSWORD=real'
    run lib 'validate_env "$HOME/.config/containers/systemd/.env"'
    assert_success
    assert_output_contains "POSTGRES_PASSWORD is not set in .env"
    assert_output_contains "PGADMIN_DEFAULT_EMAIL is not set in .env"
    refute_output_contains "POSTGRES_USER is not set"
    refute_output_contains "POSTGRES_DB is not set"
    refute_output_contains "PGADMIN_DEFAULT_PASSWORD is not set"
}

@test "validate_env warns about a changeme_ password and accepts real ones" {
    write_env 'POSTGRES_USER=u' 'POSTGRES_PASSWORD=changeme_pg' 'POSTGRES_DB=d' \
        'PGADMIN_DEFAULT_EMAIL=a@b.c' 'PGADMIN_DEFAULT_PASSWORD=changeme_pa'
    run lib 'validate_env "$HOME/.config/containers/systemd/.env"'
    assert_success
    assert_output_contains "POSTGRES_PASSWORD still uses the default placeholder"
    assert_output_contains "PGADMIN_DEFAULT_PASSWORD still uses the default placeholder"
    refute_output_contains "is not set in .env"
    : > "$HOME/.config/containers/systemd/.env"
    write_env 'POSTGRES_USER=u' 'POSTGRES_PASSWORD=hunter2' 'POSTGRES_DB=d' \
        'PGADMIN_DEFAULT_EMAIL=a@b.c' 'PGADMIN_DEFAULT_PASSWORD=t0p'
    run lib 'validate_env "$HOME/.config/containers/systemd/.env"'
    assert_success
    refute_output_contains "default placeholder"
    refute_output_contains "is not set in .env"
}

@test "validate_env reads quoted values like get_env_value" {
    write_env 'POSTGRES_USER="u"' 'POSTGRES_PASSWORD="changeme_x"' "POSTGRES_DB='d'" \
        'PGADMIN_DEFAULT_EMAIL="a@b.c"' "PGADMIN_DEFAULT_PASSWORD='good'" \
        'POSTGRES_USER="last"'
    run lib 'validate_env "$HOME/.config/containers/systemd/.env"'
    assert_success
    assert_output_contains "POSTGRES_PASSWORD still uses the default placeholder"
    refute_output_contains "PGADMIN_DEFAULT_PASSWORD still uses"
    refute_output_contains "is not set in .env"
}

@test "validate_env returns 0 with no output for a missing file" {
    run lib 'validate_env "$HOME/no-such.env"'
    assert_success
    assert_output ""
}

# ── backup_dest ───────────────────────────────────────────────

@test "backup_dest defaults to /mnt/backup" {
    run lib backup_dest
    assert_success
    assert_output "/mnt/backup"
    write_env 'OTHER=1' 'BACKUP_DEST='
    run lib backup_dest
    assert_output "/mnt/backup"
}

@test "backup_dest prefers the environment to .env" {
    write_env 'BACKUP_DEST=/from/env-file'
    run lib backup_dest
    assert_output "/from/env-file"
    BACKUP_DEST=/from/environment run lib backup_dest
    assert_output "/from/environment"
    BACKUP_DEST="" run lib backup_dest
    assert_output "/from/env-file"
}

@test "backup_dest expands a leading ~ and nothing else" {
    local value expected
    while IFS='|' read -r value expected; do
        BACKUP_DEST="$value" run lib backup_dest
        assert_equal "$value → $output" "$value → $expected"
    done <<< "~|$HOME
~/|$HOME/
~/my backups|$HOME/my backups
~other/dir|~other/dir
/srv/~/x|/srv/~/x
relative/dir|relative/dir
\$HOME/dir|\$HOME/dir"
    write_env 'BACKUP_DEST="~/from file"'
    run lib backup_dest
    assert_output "$HOME/from file"
}

# ── set_config_value, unset_config_value ──────────────────────

@test "set_config_value creates the file and its folder" {
    run lib 'set_config_value RUNTIME docker'
    assert_success
    assert_equal "$(contents "$(conf_file)")" 'RUNTIME="docker"'
}

@test "set_config_value replaces a key in place and leaves the rest" {
    write_conf '# comment' 'A="1"' 'RUNTIME=docker' 'RUNTIME_X=keep' 'B=2'
    run lib 'set_config_value RUNTIME rootful'
    assert_success
    assert_equal "$(contents "$(conf_file)")" '# comment
A="1"
RUNTIME="rootful"
RUNTIME_X=keep
B=2'
}

@test "set_config_value appends a new key" {
    write_conf 'A=1'
    run lib 'set_config_value B "two words"; get_config_value B'
    assert_output "two words"
    assert_equal "$(contents "$(conf_file)")" 'A=1
B="two words"'
}

@test "set_config_value leaves every copy of a key with the new value" {
    write_conf 'K=1' 'other=x' 'K=2'
    run lib 'set_config_value K 3'
    assert_equal "$(contents "$(conf_file)")" 'K="3"
other=x
K="3"'
}

@test "values with =, spaces, / and quotes survive being set twice" {
    local value='a=b / c "d" e$f #g'
    run lib 'set_config_value K "$1"; get_config_value K; set_config_value K "$1"; get_config_value K' "$value"
    assert_output "$value
$value"
}

@test "set_config_value keeps the file's permissions" {
    write_conf 'K=1'
    chmod 600 "$(conf_file)"
    run lib 'set_config_value K 2; set_config_value NEW 3'
    assert_equal "$(stat -c %a "$(conf_file)")" 600
}

@test "unset_config_value removes only that key, every copy" {
    write_conf 'K=1' 'KK=2' 'K_=3' '# K=4' 'K="5"'
    run lib 'unset_config_value K'
    assert_success
    assert_equal "$(contents "$(conf_file)")" 'KK=2
K_=3
# K=4'
}

@test "unset_config_value does nothing without the file or the key" {
    run lib 'unset_config_value K'
    assert_success
    [ ! -e "$(conf_file)" ]
    write_conf 'A=1'
    run lib 'unset_config_value K'
    assert_success
    assert_equal "$(contents "$(conf_file)")" 'A=1'
}

@test "writing the config never touches .env" {
    write_env 'K=secret'
    run lib 'set_config_value K 1; unset_config_value K'
    assert_equal "$(contents "$(env_file)")" 'K=secret'
}

# ── Install state ─────────────────────────────────────────────

@test "get_state returns everything after the first =" {
    write_state 'K=a=b "c" | d' 'E='
    run lib 'get_state K'
    assert_output 'a=b "c" | d'
    run lib 'get_state E'
    assert_success
    assert_output ""
}

@test "get_state takes the last of repeated keys" {
    write_state 'K=1' 'K=2'
    run lib 'get_state K'
    assert_output 2
}

@test "get_state fails for a missing file or key" {
    run lib 'get_state K'
    assert_failure 1
    write_state 'KK=1'
    run lib 'get_state K'
    assert_failure 1
    assert_output ""
}

@test "set_state creates, appends and replaces" {
    run lib 'set_state A "docker postgres llm"
        set_state B user:docker.socket,system:docker.service
        set_state A yes'
    assert_success
    assert_equal "$(contents "$(state_file)")" 'A=yes
B=user:docker.socket,system:docker.service'
}

@test "unset_state removes only that key" {
    write_state 'K=1' 'KK=2' 'K=3'
    run lib 'unset_state K'
    assert_success
    assert_equal "$(contents "$(state_file)")" 'KK=2'
    run lib 'unset_state MISSING'
    assert_success
}

@test "unset_state does nothing without the file" {
    run lib 'unset_state K'
    assert_success
    [ ! -e "$(state_file)" ]
}

@test "install state lives outside the folder a runtime removal deletes" {
    run lib 'set_state K 1; echo "$AI_ENGINEERING_LAB_STATE_FILE"'
    refute_output_contains "/.config/containers/"
}

# ── The stash a runtime removal leaves ────────────────────────

stash() { echo "$HOME/.local/state/ai-engineering-lab/runtime-removal"; }

@test "loading the library puts stashed settings back, keeping their modes" {
    raw "$(stash)/.env" 'POSTGRES_PASSWORD=secret\n'
    raw "$(stash)/.ai-engineering-lab.conf" 'RUNTIME="docker"\n'
    chmod 600 "$(stash)/.env"
    run lib 'echo "$AI_ENGINEERING_LAB_RUNTIME"'
    assert_success
    # Restored before the runtime record is read.
    assert_output "docker"
    assert_equal "$(contents "$(env_file)")" 'POSTGRES_PASSWORD=secret'
    assert_equal "$(stat -c %a "$(env_file)")" 600
    [ ! -e "$(stash)" ]
}

@test "only the missing file is restored, and nothing is overwritten" {
    raw "$(stash)/.env" 'FROM=stash\n'
    raw "$(stash)/.ai-engineering-lab.conf" 'DOCKER_MODE="rootless"\n'
    write_conf 'RUNTIME="docker"'
    run lib 'echo "$AI_ENGINEERING_LAB_RUNTIME"'
    assert_success
    assert_equal "${lines[-1]}" "docker"
    assert_equal "$(contents "$(env_file)")" 'FROM=stash'
    assert_equal "$(contents "$(conf_file)")" 'RUNTIME="docker"'
}

@test "a stash holding one file restores it" {
    raw "$(stash)/.env" 'K=1\n'
    run lib true
    assert_success
    assert_equal "$(contents "$(env_file)")" 'K=1'
    [ ! -e "$(conf_file)" ]
    [ ! -e "$(stash)" ]
}

@test "only the two settings files come out of the stash" {
    raw "$(stash)/.env" 'K=1\n'
    raw "$(stash)/other" 'x\n'
    run lib true
    assert_equal "$(ls -A "$HOME/.config/containers/systemd")" ".env"
}

@test "a stash that can't be restored is kept" {
    raw "$(stash)/.env" 'K=1\n'
    stub cp 'exit 1'
    run lib true
    assert_failure
    assert_equal "$(contents "$(stash)/.env")" 'K=1'
}

backups() { echo "$HOME/.local/state/ai-engineering-lab/settings-backups"; }
# The contents of the only backup of the named file.
backup_of() { cat "$(backups)/$1".*; }

@test "a stashed file that differs from the present one isn't thrown away" {
    raw "$(stash)/.env" 'POSTGRES_PASSWORD=original\n'
    chmod 600 "$(stash)/.env"
    write_env 'POSTGRES_PASSWORD=changeme'
    run lib true
    assert_success
    assert_equal "$(contents "$(env_file)")" 'POSTGRES_PASSWORD=changeme'
    assert_equal "$(backup_of env)" 'POSTGRES_PASSWORD=original'
    assert_equal "$(stat -c %a "$(backups)"/env.*)" 600
    assert_equal "$(stat -c %a "$(backups)")" 700
    assert_output_contains "$(echo "$(backups)"/env.*)"
    [ ! -e "$(stash)" ]
}

@test "both differing files are backed up" {
    raw "$(stash)/.env" 'FROM=stash\n'
    raw "$(stash)/.ai-engineering-lab.conf" 'DOCKER_MODE="rootless"\n'
    write_env 'FROM=present'
    write_conf 'RUNTIME="docker"'
    run lib true
    assert_success
    assert_equal "$(backup_of env)" 'FROM=stash'
    assert_equal "$(backup_of ai-engineering-lab.conf)" 'DOCKER_MODE="rootless"'
}

@test "a backup is reported on each load until it's deleted" {
    raw "$(stash)/.env" 'FROM=stash\n'
    write_env 'FROM=present'
    run lib true
    run lib true
    assert_output_contains "$(backups)/env."
    rm "$(backups)"/env.*
    run lib true
    assert_output ""
}

@test "the report stays off stdout" {
    raw "$(stash)/.env" 'FROM=stash\n'
    write_env 'FROM=present'
    run bash -c 'source "$REPO_ROOT/scripts/lib-ai-engineering-lab.sh" 2>/dev/null; echo loaded'
    assert_output "loaded"
}

@test "a stashed file identical to the present one is dropped without a word" {
    raw "$(stash)/.env" 'K=1\n'
    write_env 'K=1'
    run lib true
    assert_success
    assert_output ""
    [ ! -e "$(stash)" ]
    [ ! -e "$(backups)" ]
}

@test "a later backup doesn't replace an earlier one" {
    stub date 'echo 20260101-000000'
    write_env 'FROM=present'
    raw "$(stash)/.env" 'FROM=first\n'
    run lib true
    raw "$(stash)/.env" 'FROM=second\n'
    run lib true
    assert_success
    assert_equal "$(cat "$(backups)"/env.* | sort)" 'FROM=first
FROM=second'
}

@test "a differing file that can't be backed up stays in the stash" {
    raw "$(stash)/.env" 'FROM=stash\n'
    write_env 'FROM=present'
    stub cp 'exit 1'
    run lib true
    assert_failure
    assert_equal "$(contents "$(stash)/.env")" 'FROM=stash'
    assert_equal "$(ls -A "$(backups)")" ""
}

@test "a failed restore keeps the stash without set -e too" {
    raw "$(stash)/.env" 'K=1\n'
    stub cp 'exit 1'
    run bash -c 'source "$REPO_ROOT/scripts/lib-ai-engineering-lab.sh"; true'
    assert_equal "$(contents "$(stash)/.env")" 'K=1'
}

@test "the stash follows XDG_STATE_HOME" {
    export XDG_STATE_HOME="$HOME/state"
    raw "$XDG_STATE_HOME/ai-engineering-lab/runtime-removal/.env" 'K=1\n'
    run lib 'get_env_value K'
    assert_output 1
}

# ── The runtime record ────────────────────────────────────────

# Prints "<runtime>|<recorded docker mode>|<docker mode>" as loaded.
record() { lib 'echo "$AI_ENGINEERING_LAB_RUNTIME|$_RECORDED_DOCKER_MODE|$DOCKER_MODE"'; }

@test "without a config no runtime is recorded and Docker defaults to rootful" {
    run record
    assert_success
    assert_output "||rootful"
}

@test "the recorded runtime and Docker mode are read" {
    write_conf 'RUNTIME="docker"' 'DOCKER_MODE="rootless"'
    run record
    assert_output "docker|rootless|rootless"
}

@test "unquoted values from a rewritten config are read" {
    write_conf RUNTIME=docker DOCKER_MODE=rootful
    run record
    assert_output "docker|rootful|rootful"
}

@test "unknown runtimes and Docker modes are ignored" {
    local value
    for value in Docker DOCKER nerdctl "docker rootful" ""; do
        rm -f "$(conf_file)"
        write_conf "RUNTIME=\"$value\"" "DOCKER_MODE=\"$value\""
        run record
        assert_equal "$value → $output" "$value → ||rootful"
    done
}

@test "the last record wins, even when it's invalid" {
    write_conf 'RUNTIME=nerdctl' 'RUNTIME=docker'
    run record
    assert_output "docker||rootful"
    write_conf 'RUNTIME=other'
    run record
    assert_output "||rootful"
}

@test "an installed runtime isn't guessed" {
    fake_runtime docker
    run record
    assert_output "||rootful"
}

# ── Writing values literally ──────────────────────────────────

# Characters sed, awk and echo treat specially in some position.
SPECIAL=('a&b' 'a|b' 'a\nb' 'a\tb' 'a\\b' '\1' '\&' "trailing\\" '&' 'a/b' '%s' '$HOME' ' spaced ')

@test "set_config_value stores &, | and backslashes when replacing" {
    local value
    write_conf '# comment' 'K="old"' 'Z=last'
    chmod 640 "$(conf_file)"
    for value in "${SPECIAL[@]}"; do
        run lib 'set_config_value K "$1"; get_config_value K' "$value"
        assert_success
        assert_output "$value"
        assert_equal "$(contents "$(conf_file)")" "# comment
K=\"$value\"
Z=last"
    done
    assert_equal "$(stat -c %a "$(conf_file)")" 640
}

@test "set_state stores &, | and backslashes when replacing" {
    local value
    write_state 'A=first' 'K=old' 'Z=last'
    chmod 640 "$(state_file)"
    for value in "${SPECIAL[@]}"; do
        run lib 'set_state K "$1"; get_state K' "$value"
        assert_success
        assert_output "$value"
        assert_equal "$(contents "$(state_file)")" "A=first
K=$value
Z=last"
    done
    assert_equal "$(stat -c %a "$(state_file)")" 640
}

@test "new keys are stored literally too" {
    run lib 'set_config_value K "$1"; set_state K "$1"; get_config_value K; get_state K' 'a&b|c\nd'
    assert_output 'a&b|c\nd
a&b|c\nd'
}

@test "adding a key to a file without a final newline keeps the others" {
    raw "$(conf_file)" 'RUNTIME="docker"'
    run lib 'set_config_value DOCKER_MODE rootless
        get_config_value RUNTIME; get_config_value DOCKER_MODE'
    assert_success
    assert_output "docker
rootless"
}

@test "adding state to a file without a final newline keeps the others" {
    raw "$(state_file)" 'A=1'
    run lib 'set_state B 2; get_state A; get_state B'
    assert_success
    assert_output "1
2"
}

@test "replacing the last line of a file without a final newline works" {
    raw "$(conf_file)" 'A=1\nK=old'
    run lib 'set_config_value K new; set_config_value B 2'
    assert_equal "$(contents "$(conf_file)")" 'A=1
K="new"
B="2"'
}

@test "the setters write through a symlink" {
    mkdir -p "$(dirname "$(state_file)")"
    echo 'K=old' > "$HOME/real-state"
    ln -s "$HOME/real-state" "$(state_file)"
    run lib 'set_state K new; set_state B 2'
    assert_success
    [ -L "$(state_file)" ]
    assert_equal "$(contents "$HOME/real-state")" 'K=new
B=2'
}

@test "a failed write leaves the file as it was and fails" {
    write_conf 'RUNTIME="docker"'
    write_state 'K=old'
    stub awk 'echo partial; exit 1'
    run lib 'set_config_value RUNTIME rootful'
    assert_failure
    run lib 'set_state K new'
    assert_failure
    assert_equal "$(contents "$(conf_file)")" 'RUNTIME="docker"'
    assert_equal "$(contents "$(state_file)")" 'K=old'
    assert_equal "$(ls -A "$(dirname "$(conf_file)")")" ".ai-engineering-lab.conf"
    assert_equal "$(ls -A "$(dirname "$(state_file)")")" "install-state"
}
