;==============================================================
; editor.asm - editor loop, counts, '.', NORMAL / INSERT / REPLACE
;==============================================================

;   The wanted column (j, k) is the cursor's, unless the last command keeps
;   it (keep_want); display_update has just worked that out (cur_col).
editor_loop:
        call display_update
        ld a,(keep_want)
        or a
        jr nz,.kw
        ld hl,(cur_col)
        ld (want_col),hl
.kw:
        ld hl,(msg_ptr)         ; what is showing before this key
        ld (msg_old),hl
        xor a
        ld (grp_on),a
        ld (rec_on),a
        ld (rec_len),a
        ld (rec_ovf),a
        ld (rp_on),a
        ld h,a
        ld l,a
        ld (count),hl
        call getkey
        call count_prefix       ; [count] -> A = command key
        cp '.'
        jr nz,.go
        ld a,(dot_valid)        ; '.': replay the last change
        or a
        jr z,editor_loop
        ld hl,(count)
        ld a,h
        or l
        jr nz,.dc
        ld hl,(dot_count)
        ld (count),hl
.dc:    ld hl,dot_buf
        ld (rp_ptr),hl
        ld a,(dot_len)
        ld (rp_len),a
        ld a,1
        ld (rp_on),a
        call getkey
.go:    ld hl,keep_want
        ld (hl),0
        ld hl,rec_on
        ld (hl),1
        call rec_key
        call normal_key
        xor a
        ld (rec_on),a
        ld (rp_on),a
        ld a,(grp_on)           ; text changed: this is the new '.'
        or a
        jr z,.nodot
        ld a,(rec_ovf)
        or a
        ld a,0
        jr nz,.dv
        ld hl,cur_rec
        ld de,dot_buf
        ld bc,REC_MAX
        ldir
        ld a,(rec_len)
        ld (dot_len),a
        ld hl,(count)
        ld (dot_count),hl
        ld a,1
.dv:    ld (dot_valid),a
.nodot: call clamp_cursor
        jp editor_loop

; count_prefix: A = key. Reads [1-9][0-9]* into count (saturating).
;   Returns A = the key after the count.
count_prefix:
        cp '1'
        ret c
        cp '9'+1
        ret nc
.lp:    sub '0'
        ld e,a
        ld d,0
        ld hl,(count)
        ld b,h
        ld c,l
        add hl,hl
        jr c,.sat
        add hl,hl
        jr c,.sat
        add hl,bc
        jr c,.sat
        add hl,hl
        jr c,.sat
        add hl,de
        jr nc,.st
.sat:   ld hl,0FFFFh
.st:    ld (count),hl
        call getkey
        cp '0'
        ret c
        cp '9'+1
        jr c,.lp
        ret

; op_key: second key of d/c/y. A count there ("c2w", "d3d")
;   multiplies the count typed before the operator. In a '.' the count is
;   the whole one already (dot_count, or typed before the '.'): the recorded
;   digits are only read over.
op_key: call getkey
        cp '1'
        ret c
        cp '9'+1
        ret nc
        ld hl,(count)
        push hl
        ld hl,0
        ld (count),hl
        call count_prefix
        pop bc                  ; count before the operator
        push af
        ld a,(rp_on)
        or a
        jr nz,.rp
        ld a,b
        or c
        jr z,.x
        ld de,(count)
        ld hl,0
.m:     add hl,de
        jr c,.sat
        dec bc
        ld a,b
        or c
        jr nz,.m
        jr .st
.rp:    ld h,b
        ld l,c
        jr .st
.sat:   ld hl,0FFFFh
.st:    ld (count),hl
.x:     pop af
        ret

; get_cnt: BC = count (1 when none given).
get_cnt:
        ld bc,(count)
        ld a,b
        or c
        ret nz
        inc c
        ret

; normal_key: A = key. Keys in rep_keys run count times.
normal_key:
        ld hl,ntab
.s:     ld c,(hl)
        inc c
        dec c
        ret z                   ; unknown key: ignored
        inc hl
        cp c
        jr z,.hit
        inc hl
        inc hl
        jr .s
.hit:   ld e,(hl)
        inc hl
        ld d,(hl)
        ld hl,rep_keys
        ld bc,rep_keys_end-rep_keys
        cpir
        ex de,hl
        jr nz,jp_hl
        ld (rep_h),hl
        call get_cnt
.rl:    push bc
        ld hl,(rep_h)
        call jp_hl
        pop bc
        dec bc
        ld a,b
        or c
        jr nz,.rl
        ret
jp_hl:  jp (hl)

rep_keys:
        db "hjklwbenN",K_CTRLF,K_CTRLB,K_CTRLD,K_CTRLU
rep_keys_end:

ntab:   db 'h'
        dw k_h
        db 'j'
        dw k_j
        db 'k'
        dw k_k
        db 'l'
        dw k_l
        db '0'
        dw k_0
        db '^'
        dw k_caret
        db '$'
        dw k_dollar
        db 'G'
        dw k_G
        db 'g'
        dw k_g
        db 'w'
        dw k_w
        db 'b'
        dw k_b
        db 'e'
        dw k_e
        db K_CTRLF
        dw k_cf
        db K_CTRLB
        dw k_cb
        db K_CTRLD
        dw k_cd
        db K_CTRLU
        dw k_cu
        db K_CTRLG
        dw k_cg
        db K_CTRLL
        dw set_full
        db 'H'
        dw k_H
        db 'M'
        dw k_M
        db 'L'
        dw k_L
        db 'x'
        dw k_x
        db 'X'
        dw k_X
        db 'd'
        dw k_d
        db 'D'
        dw k_D
        db 'J'
        dw k_J
        db 'y'
        dw k_y
        db 'p'
        dw k_p
        db 'P'
        dw k_P
        db 'i'
        dw enter_insert
        db 'a'
        dw k_a
        db 'I'
        dw k_I
        db 'A'
        dw k_A
        db 'o'
        dw k_o
        db 'O'
        dw k_O
        db 'r'
        dw k_r
        db 'R'
        dw k_R
        db 'c'
        dw k_c
        db 'C'
        dw k_C
        db 'u'
        dw k_u
        db ':'
        dw k_colon
        db '/'
        dw k_slash
        db '?'
        dw k_quest
        db 'n'
        dw k_n
        db 'N'
        dw k_N
        db 0

; clamp_cursor: NORMAL mode cursor never rests on the LF of a
; non-empty line and never beyond the text.
clamp_cursor:
        call get_len
        ld a,h
        or l
        jr z,.set
        ex de,hl
        ld hl,(cursor)
        call cmp_hl_de
        jr c,.in
        ex de,hl
        dec hl
.in:    call char_at
        cp LF
        jr nz,.set
        ld a,h
        or l
        jr z,.set
        dec hl
        call char_at
        inc hl
        cp LF
        jr z,.set
        dec hl
.set:   call char_start
        ld (cursor),hl
        ret

;--------------------------------------------------------------
; motions
;--------------------------------------------------------------
k_h:    ld hl,(cursor)
        ld a,h
        or l
        ret z
        dec hl
        call char_at
        cp LF
        ret z
        jr set_cur

k_l:    ld hl,(cursor)
        call char_at
        cp LF
        ret z
        call char_next
        call char_at
        cp LF
        ret z
        jr set_cur

k_0:    ld hl,(cursor)
        call line_start
        jr set_cur

k_caret: ld hl,(cursor)
        call line_start
set_nb: call first_nb
set_cur: ld (cursor),hl
        ret

k_dollar: ld hl,(cursor)
        call line_end
        ld (cursor),hl
        ld hl,0FFFFh
        ld (want_col),hl
set_keep: ld a,1
        ld (keep_want),a
        ret

; G: last line, nG: line n
k_G:    ld hl,(count)
        ld a,h
        or l
        jr nz,goto_line
        call get_len
        ld a,h
        or l
        jr z,set_cur
        dec hl
        call line_start
        jr set_nb

; gg: first line, ngg: line n
k_g:    call getkey
        cp 'g'
        ret nz
g_go:   call get_cnt
        ld h,b
        ld l,c
; goto_line: HL = line number (1..) -> cursor (last line if beyond)
goto_line:
        dec hl
        ld b,h
        ld c,l
        ld hl,0
.lp:    ld a,b
        or c
        jr z,set_nb
        push hl
        call next_line
        call cmp_len
        jr nc,.stop
        pop de
        dec bc
        jr .lp
.stop:  pop hl
        jr set_nb

k_j:    call set_keep
        ld hl,(cursor)
        call next_line
        call cmp_len
        ret nc                  ; no next line
goto_want:
        ld de,(want_col)
        call goto_col
        jr set_cur

k_k:    call set_keep
        ld hl,(cursor)
        call line_start
        ld a,h
        or l
        ret z
        dec hl
        call line_start
        jr goto_want

; w, e, b: HL is always a character start (char_next, or char_start of the
;   byte before one) and its class is class_st's: no byte is looked at again
;   and again, however long the run of kanji.
k_w:    call get_len
        ld a,h
        or l
        ret z
        ex de,hl                ; DE = len
        ld hl,(cursor)
        call class_st
        or a
        jr z,.blank
        ld c,a
.word:  call char_next
        call class_st
        cp c
        jr z,.word
.blank: call char_at
        cp LF
        jr z,.lf
        call class_st
        or a
        jp nz,set_cur
        inc hl
        jr .blank
.lf:    inc hl
        call cmp_hl_de
        jr nc,.end
        call char_at
        cp LF
        jr nz,.blank
        jp set_cur              ; empty line
.end:   ex de,hl
        dec hl
        jp set_cur

k_e:    call get_len
        ld a,h
        or l
        ret z
        ex de,hl
        ld hl,(cursor)
.sk:    call char_next
        call cmp_hl_de
        jr nc,k_w.end
        call class_st
        or a
        jr z,.sk
        ld c,a
.lp:    ld d,h                  ; DE = the last character of the word so far
        ld e,l
        call char_next
        call class_st
        cp c
        jr z,.lp
        ex de,hl
        jp set_cur

k_b:    ld hl,(cursor)
.sk:    ld a,h
        or l
        jp z,set_cur
        dec hl
        call char_at
        cp LF
        jr nz,.nlf
        ld a,h                  ; empty line stops the motion
        or l
        jp z,set_cur
        dec hl
        call char_at
        inc hl
        cp LF
        jp z,set_cur
        jr .sk
.nlf:   call char_start
        call class_st
        or a
        jr z,.sk
        ld c,a
.lp:    ld a,c                  ; HL = a character of the word
        cp 3
        call z,lead_run         ; 2-byte ones: only pairs from there to here
        ld a,h
        or l
        jp z,set_cur
        ld d,h
        ld e,l
        dec hl
        call char_start
        call class_st
        cp c
        jr z,.lp
        ex de,hl
        jp set_cur

; lines_fwd: HL = line start, B = n (>0) -> up to n lines down.
lines_fwd:
        push hl
        call next_line
        call cmp_len
        jr nc,.stop
        pop de
        djnz lines_fwd
        ret
.stop:  pop hl
        ret

; lines_back: HL = line start, B = n (>0) -> up to n lines up.
lines_back:
        ld a,h
        or l
        ret z
        dec hl
        call line_start
        djnz lines_back
        ret

; page_rows: B = txt_rows - 2 (at least 1)
page_rows:
        ld a,(txt_rows)
        sub 2
        jr z,.one
        jr nc,.ok
.one:   ld a,1
.ok:    ld b,a
        ret

; half_rows: B = txt_rows / 2 (at least 1)
half_rows:
        ld a,(txt_rows)
        srl a
        jr nz,.ok
        inc a
.ok:    ld b,a
        ret

k_cf:   call page_rows
        ld hl,(top)
        call lines_fwd
        ld (top),hl
pg_set: call first_nb
        ld (cursor),hl
        jp set_full

k_cb:   call page_rows
        ld hl,(top)
        call lines_back
        ld (top),hl
        ld a,(txt_rows)
        dec a
        jr z,pg_set
        ld b,a
        call lines_fwd
        jr pg_set

k_cd:   call half_rows
        push bc
        ld hl,(top)
        call lines_fwd
        ld (top),hl
        pop bc
        ld hl,(cursor)
        call line_start
        call lines_fwd
        jr pg_set

k_cu:   call half_rows
        push bc
        ld hl,(top)
        call lines_back
        ld (top),hl
        pop bc
        ld hl,(cursor)
        call line_start
        call lines_back
        jr pg_set

; vis_lines: B = number of text lines on the screen (1..txt_rows)
vis_lines:
        call get_len
        ld (tmp1),hl
        ld a,(txt_rows)
        ld b,a
        ld c,0
        ld hl,(top)
.lp:    inc c
        call next_line
        ld de,(tmp1)
        call cmp_hl_de
        jr nc,.x                ; no more lines
        djnz .lp
.x:     ld b,c
        ret

; hml_n: A = min(count, lines on the screen) - 1
hml_n:  call get_cnt
        push bc
        call vis_lines
        pop de                  ; DE = count
        ld a,d
        or a
        jr nz,.cap
        ld a,e
        cp b
        jr c,.ok
.cap:   ld a,b
.ok:    dec a
        ret

; H: nth line from the top of the screen
k_H:    call hml_n
        ld hl,(top)
        or a
        jp z,set_nb
        ld b,a
        call lines_fwd
        jp set_nb

; M: middle line of the screen
k_M:    call vis_lines
        ld a,b
        dec a
        srl a
        ld hl,(top)
        jp z,set_nb
        ld b,a
        call lines_fwd
        jp set_nb

; L: nth line from the bottom of the screen
k_L:    call hml_n
        push af
        call vis_lines
        dec b
        ld hl,(top)
        jr z,.up
        call lines_fwd
.up:    pop af
        or a
        jp z,set_nb
        ld b,a
        call lines_back
        jp set_nb

;--------------------------------------------------------------
; editing
;--------------------------------------------------------------
; x: delete count chars (not past the end of the line)
k_x:    ld hl,(cursor)
        call char_at
        cp LF
        ret z
        call get_cnt
.lp:    call char_next
        dec bc
        ld a,b
        or c
        jr z,.d
        call char_at
        cp LF
        jr nz,.lp
.d:     ld de,(cursor)
        call len_bc
        call del_yank
        jp mark_line

; del_yank: HL = offset, BC = count. Yanks the characters, deletes them.
del_yank:
        ld a,b
        or c
        ret z
        push hl
        push bc
        call yank_chars         ; failure (OOM) still deletes
        pop bc
        pop hl
        jp delete_bytes

; X: delete count chars before the cursor (not before line start)
k_X:    ld hl,(cursor)
        push hl
        call line_start
        ex de,hl                ; DE = line start
        pop hl
        call get_cnt
.lp:    call cmp_hl_de
        jr z,.d
        dec hl
        call char_start
        dec bc
        ld a,b
        or c
        jr nz,.lp
.d:     ld de,(cursor)
        ex de,hl
        or a
        sbc hl,de               ; bytes to delete
        ret z
        ld b,h
        ld c,l
        ex de,hl
        ld (cursor),hl
        call del_yank
        jp mark_line

k_D:    ld hl,(cursor)
        call del_to_eol
        jp mark_line

; del_to_eol: HL = offset. Deletes up to (not including) the LF.
del_to_eol:
        push hl
        call line_end
        pop de
        call len_bc
        jp del_yank

; line_range: HL = cursor line start, BC = length of count lines
;   incl. their LF. Z if the buffer is empty.
line_range:
        call is_empty
        ret z
        ld hl,(cursor)
        call line_start
        push hl
        call get_cnt
.lp:    call next_line
        push hl
        push bc
        call get_len
        ex de,hl
        pop bc
        pop hl
        call cmp_hl_de
        jr nc,.end
        dec bc
        ld a,b
        or c
        jr nz,.lp
.end:   pop de
        call len_bc
        ld a,1
        or a
        ret

; d: dd deletes count lines, d{motion} the text it covers (see
;   op_range). What is deleted becomes the yank.
k_d:    call op_key
        cp 'd'
        jr z,.dd
        call op_range
        ret c
        ld a,e
        or a
        jr nz,del_lines
        ld (cursor),hl
        call del_yank
        jp mark_line
.dd:    call line_range
        ret z
; del_lines: HL = line start, BC = length. Deletes whole lines.
del_lines:
        push hl
        push bc
        call yank_lines         ; failure (OOM) still deletes
        pop bc
        pop hl
        call mark_lines
        push hl
        call delete_bytes
        call get_len
        ex de,hl                ; DE = len
        pop hl                  ; line start
        call cmp_hl_de
        jr c,.ok
        ld a,d                  ; deleted up to the end
        or e
        ld hl,0
        jr z,.ok
        ex de,hl
        dec hl
        call line_start
.ok:    call first_nb
        jp set_cur

; y: yy yanks count lines, y{motion} the text it covers
k_y:    call op_key
        cp 'y'
        jr z,.yy
        call op_range
        ret c
        ld a,e
        or a
        jp nz,yank_lines
        ld a,b
        or c
        ret z
        ld (cursor),hl
        jp yank_chars
.yy:    call line_range
        ret z
        jp yank_lines

; p / P: put the yank (count times) after / before the cursor. Lines
;   go below / above the cursor line, characters after / at the cursor.
k_p:    call yank_ready
        ret z
        xor a
        jr put_cmd

k_P:    call yank_ready
        ret z
        ld a,1
put_cmd:
        ld (tmp2),a             ; 0 = p, 1 = P
        ld a,(yank_chr)
        or a
        jr nz,put_chr
        call get_cnt
.lp:    push bc
        ld hl,(cursor)
        ld a,(tmp2)
        or a
        jr nz,.up
        call next_line
        jr .go
.up:    call line_start
.go:    call put_at
        pop bc
        ret c
        dec bc
        ld a,b
        or c
        jr nz,.lp
        ret

; put_chr: put the characters; the cursor ends on the last one.
put_chr:
        ld hl,(cursor)
        ld a,(tmp2)
        or a
        jr nz,.at
        call char_at
        cp LF
        jr z,.at                ; empty line
        call char_next
.at:    push hl                 ; where the text starts
        call get_cnt
.lp:    push bc
        push hl
        ld de,(buf_end)
        inc de
        ld bc,(yank_len)
        call insert_bytes
        pop hl
        pop bc
        jr c,.end
        ld de,(yank_len)
        add hl,de
        dec bc
        ld a,b
        or c
        jr nz,.lp
.end:   pop de
        call cmp_hl_de
        jr z,.set               ; nothing was put
        dec hl
        call char_start
.set:   ld (cursor),hl
        jp mark_line

put_at: push hl
        ld de,(buf_end)
        inc de
        ld bc,(yank_len)
        call insert_bytes
        pop hl
        ret c
        call first_nb
        ld (cursor),hl
        jp mark_below

; yank_ready: Z if nothing to put; otherwise makes sure a line exists.
yank_ready:
        ld hl,(yank_len)
        ld a,h
        or l
        ret z
        call ensure_line
        ld a,1
        jr nc,.nz
        xor a                   ; out of memory: behave as nothing to put
.nz:    or a
        ret

; J: join count lines (at least two)
k_J:    call get_cnt
        dec bc
        ld a,b
        or c
        jr nz,.lp
        inc c
.lp:    push bc
        call join1
        pop bc
        dec bc
        ld a,b
        or c
        jr nz,.lp
        ret

join1:  ld hl,(cursor)
        call line_end
        ld (tmp1),hl            ; LF to remove
        inc hl
        call cmp_len
        ret nc                  ; last line
.ws:    call char_at
        cp ' '
        jr z,.n
        cp TAB
        jr nz,.cnt
.n:     inc hl
        jr .ws
.cnt:   ld (tmp2),a             ; first char kept from the next line
        ld de,(tmp1)
        call len_bc
        ld (cursor),hl
        call delete_bytes
        call mark_below
        ld a,(tmp2)
        cp LF
        ret z                   ; next line was blank
        ld hl,(tmp1)
        ld a,h
        or l
        ret z
        dec hl
        call char_at
        cp LF
        ret z                   ; current line was empty
        ld hl,(tmp1)
        ld a,' '
        jp insert_char

; r: replace count chars (all must exist on the line)
k_r:    call getkey
        call is_text
        ret nz
        ld (tmp2),a
        xor a
        ld (r_trail),a
        ld a,(is_kanji)
        or a
        jr z,.sb
        ld a,(tmp2)
        call is_lead
        jr nc,k_rk
        call getkey
        call is_trail
        ret nc
        ld (r_trail),a
        jr k_rk
.sb:    call get_cnt
        ld hl,(cursor)
        push hl
        call line_end
        pop de
        or a
        sbc hl,de               ; chars up to the LF
        push hl
        or a
        sbc hl,bc
        pop hl
        ret c
        ex de,hl
.lp:    push hl
        push bc
        ld a,(tmp2)
        call put_char
        pop bc
        pop hl
        dec bc
        ld a,b
        or c
        jr z,.end
        inc hl
        jr .lp
.end:   ld (cursor),hl
        jp mark_line

; r in kanji mode: count characters become count copies of tmp2
;   (+ r_trail). All of them must exist on the line.
k_rk:   call get_cnt
        push bc
        ld hl,(cursor)
.lp:    call char_at
        cp LF
        jr z,.no
        call char_next
        dec bc
        ld a,b
        or c
        jr nz,.lp
        ld de,(cursor)
        call len_bc
        call delete_bytes
        pop bc
        ld hl,(cursor)
.ins:   ld a,(tmp2)
        call .put
        ret c
        ld a,(r_trail)
        or a
        call nz,.put
        ret c
        dec bc
        ld a,b
        or c
        jr nz,.ins
        dec hl                  ; cursor on the last new character
        ld a,(r_trail)
        or a
        jr z,.s
        dec hl
.s:     ld (cursor),hl
        jp mark_line
.no:    pop bc
        ret
; .put: A at HL, HL + 1. C on out of memory. Preserves BC.
.put:   push bc
        push hl
        call insert_char
        pop hl
        pop bc
        ret c
        inc hl
        ret

k_c:    call op_key
        cp 'c'
        jr z,k_cc
        cp 'w'
        jr z,.cw
        call op_range           ; c{motion}
        ret c
        ld a,e
        or a
        jr nz,chg_lines
        ld (cursor),hl
        call del_yank
        jp ins_mark1
.cw:    ld hl,(cursor)          ; cw: change count words
        push hl
        call get_cnt
        call cw_word
.nx:    dec bc
        ld a,b
        or c
        jr z,.go
.bl:    call char_at            ; blanks before the next word
        cp LF
        jr z,.go
        cp ' '
        jr z,.b1
        cp TAB
        jr nz,.w
.b1:    inc hl
        jr .bl
.w:     call cw_word
        jr .nx
.go:    pop de
        call len_bc
        call del_yank
        jp ins_mark1

; cw_word: HL = character start -> past one word, or one run of blanks (never
;   past the LF). Preserves BC.
cw_word:
        push bc
        call char_at
        cp LF
        jr z,.x
        call class_st
        ld c,a
.l:     call char_next
        call char_at
        cp LF
        jr z,.x
        call class_st
        cp c
        jr z,.l
.x:     pop bc
        ret

; cc: change count lines
k_cc:   call line_range
        jp z,ins_mark1
; chg_lines: HL = line start, BC = length. Replaces the lines by one
;   empty line (the last LF is kept) and starts INSERT.
chg_lines:
        ld (cursor),hl
        push hl
        push bc
        call yank_lines
        pop bc
        pop hl
        dec bc
        push hl
        push hl
        add hl,bc
        ex (sp),hl
        call line_end
        pop de                  ; DE = the LF that is kept
        call cmp_hl_de
        pop hl
        call nz,mark_lines      ; more than one line
        call delete_bytes
        jp ins_mark1

;--------------------------------------------------------------
; operator motions (d / c / y followed by a motion)
;--------------------------------------------------------------
; op_range: A = the key after d, c or y. NC: HL = start, BC = length
;   (may be 0), E = 0 for characters (within the cursor line), 1 for
;   whole lines. C: not a supported motion, or an empty buffer.
op_range:
        ld c,a
        call is_empty
        jr z,op_no
        ld hl,op_tab
.s:     ld a,(hl)
        or a
        jr z,op_no
        inc hl
        cp c
        jr z,.hit
        inc hl
        inc hl
        jr .s
.hit:   ld e,(hl)
        inc hl
        ld d,(hl)
        ex de,hl
        jp (hl)
op_no:  scf
        ret

op_tab: db 'w'
        dw o_w
        db 'e'
        dw o_e
        db 'b'
        dw o_b
        db '0'
        dw o_0
        db '^'
        dw o_caret
        db '$'
        dw o_dollar
        db 'G'
        dw o_G
        db 'g'
        dw o_g
        db 'j'
        dw o_j
        db 'k'
        dw o_k
        db 0

; do_motion: HL = motion routine, BC = times (>0). Runs it from the
;   cursor; returns HL = where it ended, the cursor is put back.
do_motion:
        ld (rep_h),hl
        ld hl,(cursor)
        push hl
.lp:    push bc
        ld hl,(rep_h)
        call jp_hl
        pop bc
        dec bc
        ld a,b
        or c
        jr nz,.lp
        xor a
        ld (keep_want),a
        ld hl,(cursor)
        pop de
        ld (cursor),de
        ret

; cnt_b: B = min(count, 255) (count 0 = 1). Destroys A, C.
cnt_b:  call get_cnt
        ld a,b
        or a
        ld b,c
        ret z
        ld b,255
        ret

; rng_span: HL = offset at the other end. The characters between it
;   and the cursor: NC, HL = start, BC = length, E = 0.
rng_span:
        ld de,(cursor)
        call cmp_hl_de
        jr nc,.o
        ex de,hl
.o:     call len_bc             ; HL = end, DE = start
        ld e,0
        or a
        ret

; rng_lines: HL = offset in the line at the other end. The lines between
;   it and the cursor line: NC, HL = start, BC = length, E = 1.
rng_lines:
        call line_start
        push hl
        ld hl,(cursor)
        call line_start
        pop de
        call cmp_hl_de
        jr c,.f
        ex de,hl                ; HL = first line, DE = last line
.f:     push hl
        ex de,hl
        call next_line          ; end of the last line
        pop de
        call len_bc
        ld e,1
        or a
        ret

; dw: up to the next word, never past the end of the line
o_w:    call get_cnt
        ld hl,k_w
        call do_motion
        jr o_clip
; de: through the end of the word
o_e:    call get_cnt
        ld hl,k_e
        call do_motion
        call char_next
; o_clip: HL = other end, limited to the end of the cursor line
o_clip: push hl
        ld hl,(cursor)
        call line_end
        pop de
        call cmp_hl_de
        jr c,.le                ; line end < other end
        ex de,hl
.le:    jr rng_span

; db: back to the start of the word, not before the start of the line
o_b:    call get_cnt
        ld hl,k_b
        call do_motion
        push hl
        ld hl,(cursor)
        call line_start
        pop de
        call cmp_hl_de
        jr nc,rng_span          ; line start >= other end
        ex de,hl
        jr rng_span

o_0:    ld hl,(cursor)
        call line_start
        jr rng_span

o_caret: ld hl,(cursor)
        call line_start
        call first_nb
        jp rng_span

o_dollar: ld hl,(cursor)
        call line_end
        jp rng_span

o_G:    ld hl,k_G
        jr o_goto

; dgg: needs the second g
o_g:    call getkey
        cp 'g'
        jp nz,op_no
        ld hl,g_go
o_goto: ld bc,1
        call do_motion
        jp rng_lines

; dj / dk: the cursor line and count lines below / above it
o_j:    ld hl,(cursor)
        call line_start
        push hl
        call cnt_b
        call lines_fwd
        jr o_jk
o_k:    ld hl,(cursor)
        call line_start
        push hl
        call cnt_b
        call lines_back
o_jk:   pop de
        call cmp_hl_de
        jp z,op_no              ; no line there
        jp rng_lines

k_C:    ld hl,(cursor)
        call del_to_eol
ins_mark1:                      ; changes insert their text once
        call mark_line
        ld bc,1
        ld (ins_rep),bc
        xor a
        jr ins_open_a

k_a:    ld hl,(cursor)
        call char_at
        cp LF
        jr z,enter_insert
        call char_next
        ld (cursor),hl
        jr enter_insert

k_I:    ld hl,(cursor)
        call line_start
        call first_nb
        ld (cursor),hl
        jr enter_insert

k_A:    ld hl,(cursor)
        call line_end
        ld (cursor),hl
        jr enter_insert

k_o:    call ensure_line
        ret c
        ld hl,(cursor)
        call next_line
        jr open_at

k_O:    call ensure_line
        ret c
        ld hl,(cursor)
        call line_start
open_at: ld (cursor),hl
        ld a,LF
        call insert_char
        ret c
        call mark_below
        call get_cnt
        ld (ins_rep),bc
        ld a,1                  ; repeats start with a new line
        jr ins_open_a

k_R:    ld bc,1
        ld (ins_rep),bc
        xor a
        ld (ins_open),a
        ld a,M_REPLACE
        jr ins_mode

enter_insert:
        call get_cnt
        ld (ins_rep),bc
        xor a
ins_open_a:
        ld (ins_open),a
        ld a,M_INSERT
; ins_mode: INSERT / REPLACE loop until ESC or Ctrl-C. With a count
;   the typed text is inserted ins_rep times in total.
ins_mode:
        ld (mode),a
        xor a
        ld (rp_trail),a
        call ensure_line
        ld hl,(cursor)
        ld (ins_start),hl
        ld a,(rec_len)          ; typed keys start here in cur_rec
        ld (sess_start),a
        call clear_msg
.lp:    ld a,(rp_on)            ; no screen update during '.'
        or a
        call z,display_update
        call getkey
        cp ESC
        jr z,.esc
        cp K_CTRLC
        jr z,.esc
        call ins_key
        jr .lp
.esc:   ld bc,(ins_rep)
        dec bc
        ld (ins_rep),bc
        ld a,b
        or c
        jr z,.exit
        ld a,(rec_ovf)          ; text not recorded completely
        or a
        jr nz,.exit
        ld a,(ins_open)
        or a
        ld a,CR
        call nz,ins_key
        ld a,(sess_start)
        ld e,a
        ld a,(rec_len)
        dec a                   ; minus the ESC
        sub e
        jr z,.esc
        ld b,a
        ld d,0
        ld hl,cur_rec
        add hl,de
.rp:    ld a,(hl)
        push hl
        push bc
        call ins_key
        pop bc
        pop hl
        inc hl
        djnz .rp
        jr .esc
.exit:  xor a
        ld (mode),a
        call mark_stat
        ld hl,(cursor)          ; like vi: cursor moves back one
        ld a,h
        or l
        ret z
        dec hl
        call char_at
        cp LF
        ret z
        ld (cursor),hl
        ret

; ins_key: A = key typed in INSERT / REPLACE mode.
ins_key:
        cp CR
        jr z,.cr
        cp BS
        jr z,.bs
        call is_text
        ret nz
        ld c,a
        ld hl,(cursor)
        ld a,(mode)
        cp M_REPLACE
        jr nz,.ins
        ld a,(rp_trail)         ; second byte of a typed 2-byte char
        or a
        jr nz,.rt
        call char_at
        cp LF
        jr z,.ins
        push hl
        call char_next
        pop de
        or a
        sbc hl,de
        ex de,hl
        dec e
        jr z,.r1
        push hl                 ; replacing a 2-byte character:
        push bc                 ; drop its trail byte
        inc hl
        ld bc,1
        call delete_bytes
        pop bc
        pop hl
.r1:    push bc
        ld a,c
        call put_char
        pop bc
        ld a,(is_kanji)
        or a
        jr z,.adv
        ld a,c
        call is_lead
        jr nc,.adv
        ld a,1
        ld (rp_trail),a
        jr .adv
.rt:    xor a
        ld (rp_trail),a
.ins:   ld a,c
        call insert_char
        ret c
.adv:   ld hl,(cursor)
        inc hl
        ld (cursor),hl
        jp mark_line
.cr:    ld hl,(cursor)
        ld a,LF
        call insert_char
        ret c
        call mark_below
        jr .adv
.bs:    ld hl,(cursor)
        ld de,(ins_start)
        call cmp_hl_de
        ret z                   ; not before the insert start
        ret c
        dec hl
        call char_at
        cp LF
        ret z                   ; not across lines
        call char_start
        ld de,(cursor)
        ld (cursor),hl
        ld a,(mode)
        cp M_REPLACE
        ret z
        ex de,hl
        call len_bc
        call delete_bytes
        jp mark_line

; is_text: Z if A is an insertable byte (TAB, 20h-7Eh, 80h-FFh).
is_text:
        cp TAB
        ret z
        cp 20h
        ret c
        cp 7Fh
        jr z,.no
        cp a
        ret
.no:    cp 20h
        ret
