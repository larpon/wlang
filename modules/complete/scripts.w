// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

// Scripts contain `@NAME@` for program, `@FN@` for program as an identifier, `@CMD@` for `Config.request` and
// `@SETUP@` for `setup_word()`.
// Shell functions complete paths, so paths are quoted, escaped and expanded like all other completions.
// NOTE: a script should never contain quote characters of its raw strings

c_bash_script :: r'# bash completion for @NAME@, add `source <(@NAME@ @CMD@ @SETUP@ bash)` to ~/.bashrc
_@FN@_complete() {
	local cur words cword
	if declare -F _get_comp_words_by_ref >/dev/null 2>&1; then
		_get_comp_words_by_ref -n "=:" cur words cword
	else
		cur="${COMP_WORDS[COMP_CWORD]}"
		words=("${COMP_WORDS[@]}")
		cword=$COMP_CWORD
	fi
	local out
	out="$(@NAME@ @CMD@ -- "${words[@]:0:cword}" "$cur" 2>/dev/null)" || return
	local nl="
"
	local tab="	"
	local directive="${out##*"$nl"}"
	if [[ $out == *"$nl"* ]]; then
		out="${out%"$nl"*}"
	else
		out=""
	fi
	COMPREPLY=()
	# bash replaces the part of the word after the last `=` or `:` only
	local keep="${cur%"${cur##*[=:]}"}"
	local line
	while IFS= read -r line; do
		if [[ -n $line ]]; then
			line="${line%%"$tab"*}"
			COMPREPLY+=("${line#"$keep"}")
		fi
	done <<<"$out"
	local path="$cur"
	if [[ $path == -*=* ]]; then
		path="${path#*=}"
	fi
	if [[ $path == [\"]* ]]; then
		path="${path:1}"
	else
		path="${path//\\/}"
	fi
	keep="${path%"${path##*[=:]}"}"
	case "$directive" in
	":dirs")
		compopt -o filenames 2>/dev/null
		while IFS= read -r line; do
			COMPREPLY+=("${line#"$keep"}")
		done < <(compgen -d -- "$path")
		;;
	":files")
		compopt -o filenames 2>/dev/null
		while IFS= read -r line; do
			COMPREPLY+=("${line#"$keep"}")
		done < <(compgen -f -- "$path")
		;;
	":files "*)
		compopt -o filenames 2>/dev/null
		while IFS= read -r line; do
			COMPREPLY+=("${line#"$keep"}")
		done < <(compgen -d -- "$path")
		local ext
		for ext in ${directive#:files }; do
			while IFS= read -r line; do
				if [[ ! -d $line ]]; then
					COMPREPLY+=("${line#"$keep"}")
				fi
			done < <(compgen -f -X "!*$ext" -- "$path")
		done
		;;
	*)
		compopt +o default 2>/dev/null
		;;
	esac
	if [[ ${#COMPREPLY[@]} -eq 1 && ${COMPREPLY[0]} == *= ]]; then
		compopt -o nospace 2>/dev/null
	fi
	return 0
}
complete -o default -F _@FN@_complete @NAME@'

c_zsh_script :: r'#compdef @NAME@
# zsh completion for @NAME@, add `source <(@NAME@ @CMD@ @SETUP@ zsh)` to ~/.zshrc after `compinit`
_@FN@() {
	local out directive line word ret=1
	local tab="	"
	local -a lines matches exts
	out="$(@NAME@ @CMD@ -- "${(@Q)words[1,CURRENT]}" 2>/dev/null)" || return 1
	lines=("${(@f)out}")
	directive="${lines[-1]}"
	lines[-1]=()
	for line in "${lines[@]}"; do
		[[ -z $line ]] && continue
		word="${line%%$tab*}"
		if [[ $line == *$tab* ]]; then
			matches+=("${word//:/\\:}:${line#*$tab}")
		else
			matches+=("${word//:/\\:}")
		fi
	done
	if (( ${#matches} )); then
		_describe -t values "@NAME@" matches && ret=0
	fi
	case "$directive" in
	(":dirs")
		_files -/ && ret=0
		;;
	(":files")
		_files && ret=0
		;;
	(":files "*)
		exts=(${=directive#:files })
		if (( ${#exts} == 1 )); then
			_files -g "*${exts[1]}" && ret=0
		else
			_files -g "*(${(j:|:)exts})" && ret=0
		fi
		;;
	esac
	return ret
}
compdef _@FN@ @NAME@'

c_fish_script :: r'# fish completion for @NAME@, add `@NAME@ @CMD@ @SETUP@ fish | source` to ~/.config/fish/config.fish
function __@FN@_complete
	set -l tokens (commandline -xpc 2>/dev/null; or commandline -opc)
	set -l current (commandline -ct)
	set -l word (string unescape -- "$current")
	set -l out (@NAME@ @CMD@ -- $tokens "$word" 2>/dev/null)
	or return
	test (count $out) -gt 0; or return
	set -l directive $out[-1]
	set -e out[-1]
	if test (count $out) -gt 0
		printf "%s\n" $out
	end
	switch $directive
		case ":dirs"
			__fish_complete_directories "$current" ""
		case ":files"
			__fish_complete_path "$current"
		case ":files *"
			__fish_complete_directories "$current" ""
			for ext in (string split " " -- (string replace ":files " "" -- $directive))
				__fish_complete_suffix $ext
			end
	end
end
complete -c @NAME@ -f -a "(__@FN@_complete)"'

c_powershell_script :: r'# PowerShell completion for @NAME@, add `@NAME@ @CMD@ @SETUP@ powershell | Out-String | Invoke-Expression` to $PROFILE
Register-ArgumentCompleter -Native -CommandName "@NAME@" -ScriptBlock {
	param($wordToComplete, $commandAst, $cursorPosition)
	$sq = [string][char]39
	$empty = if ($PSVersionTable.PSVersion -lt [version]"7.3" -or $PSNativeCommandArgumentPassing -eq "Legacy") { """""" } else { "" }
	$words = @()
	foreach ($element in $commandAst.CommandElements) {
		if ($element.Extent.StartOffset -ge $cursorPosition) {
			break
		}
		$text = if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $element.Extent.Text }
		$words += if ($text -eq "") { $empty } else { $text }
	}
	if ($wordToComplete -eq "") {
		$words += $empty
	}
	$out = @(& "@NAME@" @CMD@ "--" @words 2>$null)
	if ($LASTEXITCODE -ne 0 -or $out.Count -eq 0) {
		return
	}
	$directive = $out[-1]
	$quote = {
		param($word)
		if ($word -match "[\s$sq""`$;,(){}@|&<>#]") { $sq + ($word -replace $sq, ($sq + $sq)) + $sq } else { $word }
	}
	foreach ($line in ($out | Select-Object -SkipLast 1)) {
		if ($line -eq "") {
			continue
		}
		$parts = $line -split "`t", 2
		$help = if ($parts.Count -gt 1) { $parts[1] } else { $parts[0] }
		[System.Management.Automation.CompletionResult]::new((& $quote $parts[0]), $parts[0], "ParameterValue", $help)
	}
	if ($directive -eq ":none") {
		return
	}
	$prefix = ""
	$path = $wordToComplete
	if ($path -match "^(-[^=]*=)(.*)$") {
		$prefix = $Matches[1]
		$path = $Matches[2]
	}
	$path = $path.Trim($sq, """")
	$dir = $path.Substring(0, $path.LastIndexOfAny([char[]]"\/") + 1)
	$exts = @($directive -split " " | Select-Object -Skip 1)
	foreach ($item in @(Get-ChildItem -Path ([WildcardPattern]::Escape($path) + "*") -Force -ErrorAction SilentlyContinue)) {
		if ($item.PSIsContainer) {
			$name = $dir + $item.Name + [System.IO.Path]::DirectorySeparatorChar
		} elseif ($directive -eq ":dirs" -or ($exts.Count -gt 0 -and $exts -notcontains $item.Extension)) {
			continue
		} else {
			$name = $dir + $item.Name
		}
		[System.Management.Automation.CompletionResult]::new($prefix + (& $quote $name), $name, "ProviderItem", $name)
	}
}'

// setup_script returns the `shell` script for completing arguments of program `name`.
pub fn (c &Command) setup_script(shell string, config Config) !string {
	a :: __pick_allocator(config.allocator, context.@allocator)
	name := c.name
	script := match shell {
		'bash' { c_bash_script }
		'zsh' { c_zsh_script }
		'fish' { c_fish_script }
		'powershell' { c_powershell_script }
		else { return error('unknown shell `${shell}`, use any of ${c_supported_shells}'@error) }
	}
	if !is_shell_safe(name) {
		return error('program name `${name}` can only contain ASCII letters, digits and `-_.+`'@error)
	}
	request := config.request.fields(a)
	if request.len == 0 {
		return error('`Config.request` can not be empty'@error)
	}
	for word in request {
		if !is_shell_safe(word) {
			return error('request `${config.request}` can only contain ASCII letters, digits and `-_.+`'@error)
		}
	}
	setup := setup_word()
	if !is_shell_safe(setup) {
		return error('setup word `${setup}` can only contain ASCII letters, digits and `-_.+`'@error)
	}
	identifier := safe_identifier(name, a)
	return script.replace_each(['@NAME@', name, '@FN@', identifier, '@CMD@', request.join(' ', a), '@SETUP@', setup], a)
}

// is_shell_safe returns `true` if `word` is the same quoted and unquoted in all shells.
// TODO: think about adding a more general version of this to standard modules...
fn is_shell_safe(word string) bool {
	if word == '' {
		return false
	}
	for i := 0; i < int(word.len); i++ {
		c :: word.str[i]
		if !((c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`) || (c >= `0` && c <= `9`) || c == `-` || c == `_` || c == `.` || c == `+`) {
			return false
		}
	}
	return true
}

// safe_identifier returns `name` with all characters, except ASCII letters + digits replaced with `_`.
// TODO: think about adding a more general version of this to standard modules...
fn safe_identifier(name string, a mem.Allocator) string {
	bytes := name.bytes(a)
	for i, c in bytes {
		if !((c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`) || (c >= `0` && c <= `9`)) {
			bytes[i] = `_`
		}
	}
	return bytes.bytestr(a)
}
