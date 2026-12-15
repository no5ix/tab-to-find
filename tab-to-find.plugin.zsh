#!/usr/bin/env zsh


# 20220820 hangzhou
# 依赖 fd 和 fzf

# zsh/system: $sysparams[pid] for unique fifo names, zsh/files: zf_rm so the
# cleanup does not fork (forking is what makes widgets feel slow on macOS).
zmodload zsh/system 2> /dev/null
zmodload zsh/files 2> /dev/null
if (( $+builtins[zf_rm] )); then
    __tab_rm() { zf_rm -f "$@"; }
else
    __tab_rm() { command rm -f "$@"; }
fi
if (( $+builtins[zf_mkfifo] )); then
    __tab_mkfifo() { zf_mkfifo "$@"; }
else
    __tab_mkfifo() { command mkfifo "$@"; }
fi



# cd into the directory of the selected file
cd() {
   if [ -z $1 ]; then
#        echo "\n z : "$1
        builtin cd
        return
   fi
   if [ -d $1 ]; then
       builtin cd "$1"
   else
        if [ -e $1 ]; then
            local dir=$(dirname "$1")
    #        echo "\n dir : "${dir}
            builtin cd "$dir"
        else
            builtin cd "$1"
        fi
   fi
}

__tab_fzf_bindings() {
    autoload is-at-least
    # The fzf version does not change during a shell session, so probe it once.
    # Running `fzf --version` on every tab press forks a process for nothing.
    if [ -z "$__tab_fzf_key_bindings" ]; then
        fzf=$(__fzf_cmd_ex)

        if $(is-at-least '0.21.0' $(${=fzf} --version)); then
            __tab_fzf_key_bindings='shift-tab:up,tab:down,bspace:backward-delete-char/eof'
        else
            __tab_fzf_key_bindings='shift-tab:up,tab:down'
        fi
    fi

    echo "$__tab_fzf_key_bindings"
}

__fzf_cmd_ex() {
    [ -n "$TMUX_PANE" ] && { [ "${FZF_TMUX:-0}" != 0 ] || [ -n "$FZF_TMUX_OPTS" ]; } &&
        echo "fzf-tmux ${FZF_TMUX_OPTS:--d${FZF_TMUX_HEIGHT:-40%}} -- " || echo "fzf"
}

__pre_gen_subdir_res() {
    local dir length last_str seg type_arg 
    dir="$1"
    type_arg="$2"
    last_str="$3"
    seg="$4"

#    echo "\n __pre_gen_subdir_res last_str: ${last_str}"
   #    echo "\n __pre_gen_subdir_res type_arg: ${type_arg}"
#    echo "\n __pre_gen_subdir_res seg: ${seg}"
#    echo "\n __pre_gen_subdir_res dir: ${dir}"

    local fd_mode_args=""
    # Normal mode relies on fd defaults (no hidden or ignored entries).
    # Explicit suffix modes opt in to hidden and ignored entries.
    if [[ "$last_str" == *// ]]; then
        type_arg=" --type d"
        fd_mode_args="--hidden --no-ignore"
    elif [[ "$last_str" == *.. ]]; then
        type_arg=" --type file --type symlink"
        fd_mode_args="--hidden --no-ignore"
    fi

    if [ -z "$seg" ]; then
        length=3
    elif [ "$dir" = "/" ]; then
        length=2
    else
        dir="${dir/#'~'/$HOME}"  # 把 ~/blabla 转为 /Users/musk 不然 -d 判断会有问题
        length=$(( ${#dir} + 2 ))  # 得到 dir 的字符串长度
    fi

#    echo "fd . $dir --follow -HI --exclude '.git' --exclude '.svn' $type_arg --max-depth 1 2>/dev/null | cut -b $(( ${length} ))- | command sed s'/\/$//'"

    fd . "$dir" --follow --no-ignore-vcs --exclude '.git' --exclude '.svn' $fd_mode_args ${=type_arg} --max-depth 1 2>/dev/null | cut -b ${length}"-" | command sed s'/\/$//' | while read -r line; do
        if [[ "$line:u" == *"$seg:u"* ]]; then
            echo "$line"
        fi
    done
}

__gen_fd_cmd() {
    local dir length type_arg max_depth_arg last_str seg
    dir="$1"
    type_arg="$2"
    last_str="$3"
    seg="$4"

#    一共有几种情况:
#    - `cd doc/test_folder/` ,而 test_folder 存在,  此时应该要递归搜索 doc下的所有目录和文件, 因为这个最后的/大概率是本脚本帮用户加上的
#    - `cd doc/test_folder` , 而 test_folder 存在, 此时应该要递归搜索 doc下的所有
#    - `cd doc/dafadfa` , 而 dafadfa 不存在, 此时应该要递归搜索 doc下的所有
#    - `cd doc/dafadfa/` , 而 dafadfa/ 不存在, 此时应该要只搜索 doc下的这一层的目录, 而非递归

#    echo "\n __gen_fd_cmd last_str: ${last_str}"
#    echo "\n __gen_fd_cmd type_arg: ${type_arg}"
#    echo "\n __gen_fd_cmd dir: ${dir}"

    local fd_mode_args=""
    if [[ "$last_str" == *// ]]; then
        # max_depth_arg=" --max-depth 1"
        type_arg=" --type d"
        fd_mode_args="--hidden --no-ignore"
    # elif [[ "$last_str" == */ && ! -e $last_str ]]; then
    #     max_depth_arg=" --max-depth 1"
    #     type_arg=" --type d"
    fi

    if [[ "$last_str" == *.. ]]; then
        # max_depth_arg=" --max-depth 1"
        type_arg=" --type file --type symlink"
        fd_mode_args="--hidden --no-ignore"
    fi
    
    if [ -z "$seg" ]; then
        length=3
    elif [ "$dir" = "/" ]; then
        length=2
    else
        dir="${dir/#'~'/$HOME}"  # 把 ~/blabla 转为 /Users/musk 不然 -d 判断会有问题
        length=$(( ${#dir} + 2 ))  # 得到 dir 的字符串长度
    fi
#    echo "fd . $dir --follow -HI --exclude '.git' --exclude '.svn' $type_arg --max-depth 1 2>/dev/null | cut -b ${length}"-" | command sed s'/\/$//'"
    # Cap the candidate list (tab_to_find_max_results, default 50000): a recursive
    # `fd --follow` from a home directory can stream hundreds of thousands of paths,
    # which only makes fzf slower to fill. head exits, so the walk dies on SIGPIPE.
    local max_results=${tab_to_find_max_results:-50000}
    echo "fd . $dir --follow --no-ignore-vcs --exclude '.git' --exclude '.svn' $fd_mode_args $type_arg $max_depth_arg 2>/dev/null | cut -b ${length}"-" | command sed s'/\/$//' | head -n $max_results"
}

# Stop the fd walk that feeds fzf. With job control each background job is its
# own process group, so killing the group takes fd, cut, sed and head down at
# once. Without it the subshell dies and its children get SIGPIPE as soon as
# they write into the fifo nobody reads any more.
__tab_stop_fd_gen() {
    local pid="$1"
    [ -z "$pid" ] && return 0
    kill -- "-$pid" 2>/dev/null
    kill "$pid" 2>/dev/null
    disown "$pid" 2>/dev/null
    return 0
}

# Paste the selected file path(s) into the command line
#
# fd is a recursive walk and is usually still running when the user picks a
# result. In a plain `fd | fzf | while read` pipeline zsh waits for *every*
# stage, so the walk has to finish before LBUFFER is touched: that is the 2-5
# second "stuck" delay right after pressing enter (fd sits quiet inside a big
# subtree, so it does not even get the SIGPIPE that would end it early).
# The walk therefore writes into a fifo and runs as a background job: fzf reads
# the fifo, and the job is killed the moment fzf returns, so the selected path
# lands on the command line immediately. The plain pipeline is kept as a
# fallback for systems where the fifo cannot be created.
__get_fd_result() {
#    echo "\n s1 : \n"$1
#    echo "\n"
#    local cmd="command fd . --follow -HI --exclude '.git' --exclude '.svn' --type f --max-depth 5 2>/dev/null"
    local cmd="$1"
    # __tab_fzf_bindings is warmed up by _tab_complete, in the widget's own (non
    # subshell) context, so the probe result survives across tab presses.
    fzf_bindings="${__tab_fzf_key_bindings:-$(__tab_fzf_bindings)}"
    setopt localoptions pipefail no_aliases no_notify 2> /dev/null
    local item ret gen_pid fifo
    local fzf_opts="--height ${FZF_TMUX_HEIGHT:-40%} --reverse --bind=ctrl-z:ignore --bind '${fzf_bindings}' $FZF_DEFAULT_OPTS $FZF_CTRL_T_OPTS"
#    eval "$cmd" | FZF_DEFAULT_OPTS="--height ${FZF_TMUX_HEIGHT:-40%} --reverse --bind=ctrl-z:ignore $FZF_DEFAULT_OPTS $FZF_CTRL_T_OPTS" $(__fzf_cmd_ex) -m "$@" | while read item; do
    local tmpd="${TMPDIR:-/tmp}"
    tmpd="${tmpd%/}"
    fifo="$tmpd/tab-to-find.$$.${sysparams[pid]}"

    if __tab_mkfifo "$fifo" 2>/dev/null; then
        ( eval "$cmd" < /dev/null > "$fifo" 2>/dev/null ) &
        gen_pid=$!
        FZF_DEFAULT_OPTS="$fzf_opts" $(__fzf_cmd_ex) -m --query "$2" < "$fifo" | while read -r item; do
            echo -n "${(q)item}"
        done
        ret=$?
        __tab_stop_fd_gen "$gen_pid"
    else
        eval "$cmd" | FZF_DEFAULT_OPTS="$fzf_opts" $(__fzf_cmd_ex) -m --query "$2" | while read -r item; do
            echo -n "${(q)item}"
        done
        ret=$?
    fi

    __tab_rm "$fifo"
    echo
    return $ret
}

# 这个不是提前fd生成好结果供挑选, 而是直接 fzf 动态 fd 的, 适合深度搜索, depth 在 1 层的用 _tab_complete 函数比较适合
_tab_complete() {
    setopt localoptions nonomatch
    local l matches fzf tokens last_str fd_cmd fd_res seg cmd dir
    local is_pre_gen=0

    # Cache the fzf key bindings here: __get_fd_result runs inside a command
    # substitution, so a probe there would be thrown away and re-run on every tab.
    __tab_fzf_bindings > /dev/null

    tokens=(${(z)LBUFFER})
    cmd=${tokens[1]}
    dir="$1"
    last_str="$3"
    seg="$4"

#    echo "\n __fzf_file_widget_ex s1: $1"
#    echo "\n __fzf_file_widget_ex s2: $2"
#    echo "\n __fzf_file_widget_ex s3: $3"
#    echo "\n __fzf_file_widget_ex s4: $4"
#    echo "\n __fzf_file_widget_ex cmd: ${cmd}"
#    echo "\n __fzf_file_widget_ex seg: ${seg}"
#    echo "\n __fzf_file_widget_ex dir: ${dir}"
#    echo "\n __fzf_file_widget_ex last_str: ${last_str}"

    # 如果用户要搜索的东西已经存在了, 用户还是按了tab, 那说明不是用户想要的结果, 那就继续递归搜索下面的所有的
    # 如果用户要搜索的东西不存在那就先试着搜索当前文件夹下的
    if [[ ! -e $last_str && -n $seg ]]; then
        #        echo "\n enter pre gen"
#        __pre_gen_subdir_res $@
#        return
        
        l=$(__pre_gen_subdir_res $@)
    #   如果检测当前文件夹的只有一个返回结果, 而且不为空字符串则直接补全, 否则在子文件夹里递归搜索
        local l_lines=${#${(f)l}}
        if [[ -n "$l" && $l_lines -eq 1 ]]; then
    #        echo "\n only 1: "$l
    #        echo "\n"
            is_pre_gen=1
            fd_res=${(q)l}
        fi
    fi

    if ! [ -n "$fd_res" ]; then
#        __gen_fd_cmd $@
#        return
        
        fd_cmd=$(__gen_fd_cmd $@)
    #    echo "__fzf_file_widget_ex fd_cmd:\n "${fd_cmd}
#        echo "\n __fzf_file_widget_ex 2 last_str: "${last_str}
#        echo "\n __fzf_file_widget_ex seg: "${seg}
        fd_res=$(__get_fd_result $fd_cmd $seg)
    fi

#    echo "\n __fzf_file_widget_ex fd_res: "${fd_res}

    if [ -n "$fd_res" ]; then

#        echo "4 LBUFFER: "${LBUFFER}
#        echo "tokens: "${tokens}
#        echo "1 last_str: "${last_str}

    #    - 需要删除最后一个斜杠后面的字符串的情况:
    #       1. 比如用户输入 `cd /home/musk/bb/` 如果 bb 这个文件目录不存在, 那用户如果选了候选的 `bilibili`, 那应该去掉`bb/`替换成`bilibili/`
    #       2. `cd /home/musk/bb` , 注意此时没有最后的斜杠, 如果 bb 这个文件目录不存在, 那用户如果选了候选的 `bilibili` , bb 替换成 `bilibili/`
    #    - 不需要删除最后一个斜杠后面的字符串的情况:
    #       1. 比如用户输入 `cd /home/musk/doc/` 如果 doc 这个文件目录存在, 那用户如果选了候选的 `acfun`, 那应该变为 `cd /home/musk/acfun/`
    #       2. `cd /home/musk/doc/acfun` , 那用户如果选了候选的 `acfun`, 那用户的输入应该保持不变, 而不是变为 `cd /home/musk/doc/acfunacfun`

        if [[ ${dir[-1]} != / ]]; then
            dir="$dir/"
        fi

        tokens_cnt=${#tokens[*]}
#        echo "#tokens: "${tokens_cnt}
    #    当已经有的用户输入用空格 split 之后的元素大于 2 之后, 比如 `mv doc ppt` , 那此时 tokens_cnt 为 3
    #    当大于 2 的时候此时应该把 LBUFFER 变成 `mv doc `
    #    当小于等于 2 的时候, 比如 `cd do/` 此时应该把 LBUFFER 变成 `cd `
        if [ $tokens_cnt -gt 2 ]; then
            LBUFFER=""
            i=1
            while [ $i -lt $tokens_cnt ]
            do
                LBUFFER=$LBUFFER"${tokens[$i]} "
                let i++
            done
        else
            LBUFFER="${tokens[1]} "
        fi

#        echo "\n before LBUFFER: "${LBUFFER}
#        echo "\n 2 last_str : "${last_str}
#        echo "after  LBUFFER: "${LBUFFER}
#        echo "5 last_str : "${last_str}
#        echo "dir : "${dir}
#        echo "fd_res : "${fd_res}
#        echo "last_str+fd_res : "${last_str}${fd_res}

#        if [ "$dir" = "~/" ]; then
#            # 因为这个搜出来的就直接是 /Users/muskblabla 的形式, 所以 dir 得置空
#            dir=""
#        fi
        local final_path_str="${dir}${fd_res}"
        final_path_str="${final_path_str/#$HOME/~}"  # 把 `/Users/musk` 这种替换成 `~/`
        LBUFFER="${LBUFFER}${final_path_str}"

#        echo "\n final_path_str: "${final_path_str}
        local absPath="${final_path_str/#'~'/$HOME}"  # 把 ~/blabla 转为 /Users/musk 不然 -d 判断会有问题
#        echo "\n absPath: "${absPath}
        if [[ -d ${absPath} && ! -L ${absPath} ]]; then  # 如果是文件夹且不是符号链接(因为软链接也能通过 -d 检测)就在后面加个 /
            LBUFFER="${LBUFFER}/"
        fi
#        echo "\n after LBUFFER: "${LBUFFER}
    fi

    local ret=$?

    # Repaint without re-running the prompt hooks: macOS Terminal.app is slow at
    # repainting a whole prompt (precmd + prompt expansion), and that repaint is
    # part of what makes the line look "stuck" right after fzf closes. The
    # completion only edits the buffer, so a plain redisplay is enough.
    # Set __tab_to_find_repaint=reset-prompt to get the old behaviour back.
    if [ "${__tab_to_find_repaint:-redisplay}" = "reset-prompt" ]; then
        zle reset-prompt
    elif [ $is_pre_gen -eq 1 ]; then
        zle redisplay
        typeset -f zle-line-init >/dev/null && zle zle-line-init
    else
        zle redisplay
    fi

    return $ret
}

tab-completion() {
    setopt localoptions noshwordsplit noksh_arrays noposixbuiltins
    local tokens cmd dir seg
    local last_str=""
    local type_arg="--type file --type directory --type symlink"

    tokens=(${(z)LBUFFER})
    tokens_cnt=${#tokens[*]}
    cmd=${tokens[1]}

    if [ $tokens_cnt -ge 2 ]; then
        last_str=${tokens[-1]}
    fi

    if [[ "$last_str" = "../" || "$last_str" = ".." ]]; then
        dir=".."
    elif [[ "$last_str" = "~/" || "$last_str" = "~" ]]; then
        dir="~"
    else
        dir="${last_str:h}"
    fi

    # 获取要放到 fzf 窗口的待搜字符串 seg
    if [[ "${last_str}" == "-"* || "${last_str}" == "--"* || "$last_str" = "../" || "$last_str" = ".." || "$last_str" = "~/" || "$last_str" = "~" ]]; then
        seg=""
    else
        seg="${last_str:t}"
        if [[ "${seg}" == *".." || "${seg}" == *"//" ]]; then
            seg=${seg%??}
        fi
    fi

    # 空tab 直接搜索
    if [ -z "${LBUFFER}" ]; then
        # 注意这些参数的摆放位置, 因为 seg 和 last_str 是有可能为空的, 如果放在中间的话, shell 会导致 $3 变 $2 , 因为空字符串不被视为一个参数
        _tab_complete ${dir} ${type_arg} ${last_str} ${seg}
        return
    fi

    # 类似 `ln -` 和 `ln --` 这种就不用补了
    if [[ "${LBUFFER}" == *" -" || "${LBUFFER}" == *" --" ]]; then
        zle ${__tab_default_completion:-expand-or-complete}
        return
    fi

    declare -A fd_type_2_cmd
    fd_type_2_cmd["file"]="cat tac nl more less head tail vim vi"
    fd_type_2_cmd["directory"]="rmdir mkdir cd ls ll l"
    fd_type_2_cmd["anything"]="rm chmod chown cp mv ln"

    local shouldTakeover=0
    # 用 ${=...} 做单词拆分, 不要写成 $(echo ...): 每次 tab 都 fork 一个进程最费
    for cmd_str in ${=fd_type_2_cmd["directory"]}; do
        if [ "$cmd" = "$cmd_str" ]; then
            shouldTakeover=1
            type_arg="--type directory"
            break
        fi
    done
    if [ $shouldTakeover -ne 1 ]; then
        for cmd_str in ${=fd_type_2_cmd["file"]}; do
            if [ "$cmd" = "$cmd_str" ]; then
                shouldTakeover=1
                type_arg="--type file"
                break
            fi
        done
        if [ $shouldTakeover -ne 1 ]; then
            for cmd_str in ${=fd_type_2_cmd["anything"]}; do
                if [ "$cmd" = "$cmd_str" ]; then
                    shouldTakeover=1
                    break
                fi
            done
        fi
    fi

#    echo "\n tab-completion dir: "${dir}
#    echo "\n tab-completion seg: "${seg}
#    echo "\n tab-completion type_arg: "${type_arg}
#    echo "\n tab-completion last_str: "${last_str}
#    echo "\n tab-completion cmd: "${cmd}
#    echo "\n tab-completion shouldTakeover: "${shouldTakeover}

    if [ $shouldTakeover -eq 1 ]; then
        # 注意这些参数的摆放位置, 因为 seg 和 last_str 是有可能为空的, 如果放在中间的话, shell 会导致 $3 变 $2 , 因为空字符串不被视为一个参数
        _tab_complete ${dir} ${type_arg} ${last_str} ${seg}
    else
        zle ${__tab_default_completion:-expand-or-complete}
    fi
}

[ -z "$__tab_default_completion" ] && {
    binding=$(bindkey '^I')
    # $binding[(s: :w)2]
    # The command substitution and following word splitting to determine the
    # default zle widget for ^I formerly only works if the IFS parameter contains
    # a space via $binding[(w)2]. Now it specifically splits at spaces, regardless
    # of IFS.
    [[ $binding =~ 'undefined-key' ]] || __tab_default_completion=$binding[(s: :w)2]
    unset binding
}

zle -N tab-completion
if [ -z $tab_custom_binding ]; then
    tab_custom_binding='^I'
fi
bindkey "${tab_custom_binding}" tab-completion

