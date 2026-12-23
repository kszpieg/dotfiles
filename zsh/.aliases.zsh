# zshrc config
# update oh-my-zsh and the git-cloned custom plugins
_zshup() {
	local plugin rc=0
	for plugin in "${ZSH_CUSTOM:-$ZSH/custom}"/plugins/*(N/); do
		[[ -d "$plugin/.git" ]] || continue
		echo "=== ${plugin:t} ==="
		git -C "$plugin" pull --ff-only || rc=1
	done
	echo "=== oh-my-zsh ==="
	zsh -f "$ZSH/tools/upgrade.sh" || rc=1
	return rc
}

# reload shell; with -u also update oh-my-zsh and custom plugins
reload() {
	[[ "$1" == "-u" ]] && _zshup
	exec zsh
}
alias zshconfig="vim $HOME/.zshrc"

# starship config
alias shipcfg="vim $HOME/.config/starship.toml"

# config aliases
alias aliases="vim $HOME/.aliases.zsh"

# system update aliases
if [[ -f /etc/os-release ]]; then
    . /etc/os-release
    case "$ID" in
        fedora)
            alias i="sudo dnf install"
            alias u="sudo dnf update"
            alias uu="sudo dnf upgrade"
            alias r="sudo dnf remove"
            ;;
        ubuntu|debian)
            alias i="sudo apt install"
            alias u="sudo apt update"
            alias uu="sudo apt upgrade"
            alias r="sudo apt remove"
            ;;
    esac
fi

# ai tools update; every tool here has an `update` subcommand, missing ones are skipped
_ai_tools=(codex copilot claude agy)
function aiup {
	local tool rc=0
	for tool in $_ai_tools; do
		(( $+commands[$tool] )) || continue
		echo "=== $tool ==="
		"$tool" update || rc=1
		echo
	done
	return rc
}

# update everything on this host, list what changed and start a fresh shell
# (functions here are defined before the rg/fd/bat aliases below, keep it that way)
upall() {
	local -a report failed
	sudo -v || return 1
	case "$ID" in
		ubuntu|debian)
			# Proxmox VE host: upgrade by hand, after a backup and with the plan reviewed
			if [[ -d /etc/pve ]]; then
				report+=("apt: skipped on Proxmox VE, run: sudo apt update && sudo apt full-upgrade")
			else
				_upall_step apt _upall_snap_dpkg _upall_apt
			fi
			;;
		fedora)        _upall_step dnf _upall_snap_rpm _upall_dnf ;;
	esac
	(( $+commands[snap] ))    && _upall_step snap _upall_snap_snap sudo snap refresh
	(( $+commands[flatpak] )) && _upall_step flatpak _upall_snap_flatpak flatpak update -y
	(( $+commands[brew] ))    && _upall_step brew _upall_snap_brew _upall_brew
	_upall_step "ai tools" _upall_snap_ai aiup
	(( $+commands[tldr] ))    && _upall_step tldr : tldr --update
	_upall_step zsh _upall_snap_zsh _zshup

	print -P "\n%B=== summary ===%b"
	print -l -- $report
	(( ${#failed} )) && print -P "%F{red}failed: ${failed[*]}%f"
	exec zsh
}

_upall_apt()  { sudo apt update && sudo apt upgrade -y && sudo apt autoremove -y; }
_upall_dnf()  { sudo dnf upgrade -y && sudo dnf autoremove -y; }
_upall_brew() { brew upgrade && brew cleanup; }

# snapshots: one "name version" line per installed thing, diffed before/after a step
_upall_snap_dpkg() {
	dpkg-query -W -f='${Status} ${binary:Package} ${Version}\n' | awk '$3 == "installed" {print $4, $5}'
}
_upall_snap_rpm()     { rpm -qa --qf '%{NAME}.%{ARCH} %{VERSION}-%{RELEASE}\n'; }
_upall_snap_snap()    { snap list | awk 'NR > 1 {print $1, $2}'; }
_upall_snap_flatpak() { flatpak list --columns=application,branch,active | awk '{print $1 "//" $2, $3}'; }
_upall_snap_brew()    { brew list --versions | awk '{print $1, $NF}'; }
_upall_snap_ai() {
	local tool
	for tool in $_ai_tools; do
		(( $+commands[$tool] )) && echo "$tool $("$tool" --version 2>/dev/null | head -n 1)"
	done
}
_upall_snap_zsh() {
	local plugin
	for plugin in "${ZSH_CUSTOM:-$ZSH/custom}"/plugins/*(N/); do
		[[ -d "$plugin/.git" ]] && echo "${plugin:t} $(git -C "$plugin" rev-parse --short HEAD)"
	done
	echo "oh-my-zsh $(git -C "$ZSH" rev-parse --short HEAD)"
}

# run one upall step: label, snapshot function (":" for none), update command...
# appends to upall's report/failed arrays (zsh locals are visible to callees)
_upall_step() {
	local label=$1 snap=$2 before after
	shift 2
	print -P "\n%B=== $label ===%b"
	before=$($snap 2>/dev/null)
	"$@" || failed+=("$label")
	after=$($snap 2>/dev/null)
	_upall_diff "$label" "$before" "$after"
}

# turn two snapshots into report lines: "~ name old → new", "+ name ver", "- name ver"
_upall_diff() {
	local label=$1 line name
	local -A old new
	local -a changes
	if [[ -z $2 && -z $3 ]]; then
		report+=("$label: done")
		return
	fi
	for line in ${(f)2}; do old[${line%% *}]=${line#* }; done
	for line in ${(f)3}; do new[${line%% *}]=${line#* }; done
	for name in ${(ko)new}; do
		if (( ! ${+old[$name]} )); then
			changes+=("  + $name ${new[$name]}")
		elif [[ ${old[$name]} != ${new[$name]} ]]; then
			changes+=("  ~ $name ${old[$name]} → ${new[$name]}")
		fi
	done
	for name in ${(ko)old}; do
		(( ${+new[$name]} )) || changes+=("  - $name ${old[$name]}")
	done
	if (( ${#changes} )); then
		report+=("$label (${#changes}):" $changes)
	else
		report+=("$label: no changes")
	fi
}

# suffix aliases
alias -s md="bat"
if (( $+commands[jless] )); then
    alias -s json="jless"
else
    alias -s json="bat"
fi

# cat alternative
alias cat="bat"
alias pcat="bat --style=plain"

# ls alternative
alias ls="eza --icons --group-directories-first"
alias lsl="eza --icons --group-directories-first -lgh --git"
alias lsa="eza --icons --group-directories-first -lghA --git"
alias lst="eza --icons --group-directories-first -lgh --tree --level 2 --git"
alias lsta="eza --icons --group-directories-first -lghA --tree --level 2 --git"

# DNS tool - doggo, with dig as a fallback on servers
if (( $+commands[doggo] )); then
    alias dns="doggo"
elif (( $+commands[dig] )); then
    alias dns="dig"
fi

# man alternative
alias help="tldr"

# grep alternative
alias grep="rg"

# find alternative
alias find="fd"

# jump back n directories at a time
alias ..="cd .."
alias ...="cd ../.."
alias ....="cd ../../.."
alias .....="cd ../../../.."
alias ......="cd ../../../../.."

# clear
alias cl="clear"

# python stuff
alias py="python3"

# set proper base path for repos: ~/repos, then the WSL drive and finally $HOME
REPOS_PATH=$HOME
for dir in "$HOME/repos" /mnt/e/repos; do
	if [[ -d "$dir" ]]; then
		REPOS_PATH="$dir"
		break
	fi
done
unset dir

# jump to repos directory
alias rp="cd $REPOS_PATH"

# git aliases
# update submodule recursively to latest remote commit
alias gsur="gsu --remote --recursive"
# push to origin and github (git pushall in .gitconfig)
alias gpa="git pushall"

# pin spycode's blowfish theme submodule to a specific tag/commit
spypin() {
	local ref="$1"
	local theme_path="$REPOS_PATH/websites/spycode/themes/blowfish"
	if [[ -z "$ref" ]]; then
		echo "usage: spypin <tag-or-commit>   (pins spycode's blowfish theme submodule)"
		return 1
	fi
	( cd "$theme_path" && git fetch --tags && git checkout "$ref" ) || return 1
	echo "→ blowfish theme now on $ref (detached HEAD)"
	echo "→ don't forget: cd $REPOS_PATH/websites/spycode && git add themes/blowfish && git commit"
}

# jump to dotfiles (resolved from the real location of this file)
alias dotfiles="cd ${${(%):-%x}:A:h:h}"

# ntfy admin CLI with the host's config, run as the service user
if [[ -f /etc/ntfy/gwaihir.yml ]]; then
  ntfyadm() { sudo -u ntfy env NTFY_CONFIG_FILE=/etc/ntfy/gwaihir.yml ntfy "$@"; }
fi

# weather
alias wroclaw="curl wttr.in/wroclaw"
alias przemysl="curl wttr.in/przemysl"
alias krakow="curl wttr.in/krakow"
