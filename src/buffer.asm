;==============================================================
; buffer.asm - gap buffer and line primitives
;
;   [buf_start .. gap_start)  text before gap
;   [gap_start .. gap_end)    gap (free memory)
;   [gap_end   .. buf_end)    text after gap
;   buf_end                   LF sentinel: offset "len" reads as LF
;   buf_end+1 ..              yank line (yank_len bytes)
;
; Positions are logical byte offsets 0..len.
; Invariant: text is empty or ends with LF.
;==============================================================

; len_bc: BC = DE = HL - DE, HL = the old DE. Flags from the
;   subtraction.
len_bc: or a
        sbc hl,de
        ld b,h
        ld c,l
        ex de,hl
        ret

; ofs_hl: HL = HL - buf_start (text offset). DE = buf_start on return;
;   flags are the ones from the subtraction.
ofs_hl: ld de,(buf_start)
        or a
        sbc hl,de
        ret

; get_len: HL = text length. Destroys DE.
get_len:
        ld hl,(gap_start)
        call ofs_hl
        ex de,hl
        ld hl,(buf_end)
        push de
        ld de,(gap_end)
        sbc hl,de               ; carry is clear here
        pop de
        add hl,de
        ret

; is_empty: Z if the buffer is empty. Destroys DE, HL.
is_empty:
        call get_len
        ld a,h
        or l
        ret

; ptr_of: HL = offset -> HL = address. Preserves A, BC, DE.
ptr_of:
        push de
        ld de,(buf_start)
        add hl,de
        ld de,(gap_start)
        or a
        sbc hl,de
        jr nc,.post
        add hl,de
        pop de
        ret
.post:  ld de,(gap_end)
        add hl,de
        pop de
        ret

; char_at: HL = offset -> A = byte. Preserves BC, DE, HL.
char_at:
        push hl
        call ptr_of
        ld a,(hl)
        pop hl
        ret

; cmp_hl_de: flags of HL-DE (C: HL<DE, Z: equal). Preserves regs.
cmp_hl_de:
        push hl
        or a
        sbc hl,de
        pop hl
        ret

; cmp_len: compare HL against the text length, like cmp_hl_de.
;   HL is kept, DE = length.
cmp_len:
        push hl
        call get_len
        ex de,hl
        pop hl
        jp cmp_hl_de

; move_gap: HL = offset. Gap is moved to that offset. Destroys all.
move_gap:
        ld de,(buf_start)
        add hl,de               ; target gap_start
        ld de,(gap_start)
        or a
        sbc hl,de
        ret z
        jr c,.left
        ld b,h                  ; move right: HL bytes after gap -> before
        ld c,l
        ld hl,(gap_end)
        ld de,(gap_start)
        ldir
        ld (gap_start),de
        ld (gap_end),hl
        ret
.left:  xor a                   ; BC = -HL
        sub l
        ld c,a
        sbc a,a
        sub h
        ld b,a
        ld hl,(gap_start)
        dec hl
        ld de,(gap_end)
        dec de
        lddr
        inc hl
        inc de
        ld (gap_start),hl
        ld (gap_end),de
        ret

; insert_char: HL = offset, A = char. C on out of memory.
insert_char:
        ld (ins_tmp),a
        ld de,ins_tmp
        ld bc,1
; insert_bytes: HL = offset, DE = source, BC = count. C on out of
;   memory (buffer unchanged). Source must not be inside the text.
insert_bytes:
        ld a,b
        or c
        ret z
        push hl
        ld hl,(gap_end)
        push de
        ld de,(gap_start)
        or a
        sbc hl,de               ; gap size
        pop de
        sbc hl,bc               ; carry is clear here
        pop hl
        jp c,err_oom
        call u_ins              ; undo record (preserves all)
        call ln_touch
        push de
        push bc
        call move_gap
        pop bc
        pop hl
        ld de,(gap_start)
        ldir
        ld (gap_start),de
set_modified:
        ld a,1
        ld (modified),a
        or a
        ret

; delete_bytes: HL = offset, BC = count.
delete_bytes:
        ld a,b
        or c
        ret z
        call ln_touch
        push hl
        push bc
        call move_gap
        pop bc
        pop hl
        call u_del              ; undo record: bytes are at gap_end
        ld hl,(gap_end)
        add hl,bc
        ld (gap_end),hl
        jr set_modified

; put_char: HL = offset, A = char (overwrite in place).
put_char:
        push af
        call u_put              ; undo record (preserves HL)
        call ptr_of
        pop af
        ld (hl),a
        jr set_modified

; ensure_line: an empty buffer gets one empty line. C on OOM.
ensure_line:
        call is_empty
        ret nz
        ld a,LF
        jr insert_char

; buf_clear: empty text, reset view. Yank is kept.
buf_clear:
        ld hl,(buf_start)
        ld (gap_start),hl
        ld hl,(buf_end)
        ld (gap_end),hl
        ld hl,0
        ld (cursor),hl
        ld (top),hl
        ld (leftcol),hl
        ld (ln_off),hl
        ld (ln_num),hl
        xor a
        ld (modified),a
        ld (u_valid),a          ; nothing to undo in a new text
        ret

; yank_set: HL = line start, BC = length (>0). Copies the line into
;   the yank area above buf_end. C on out of memory.
yank_set:
        push bc
        call move_gap           ; line now starts at gap_end
        pop bc
        ld hl,(yank_len)
        or a
        sbc hl,bc               ; d = yank_len - n  (buf_end moves by d)
        jr z,.copy
        push bc
        jr nc,.shift            ; shrinking always fits
        push hl
        ex de,hl
        ld hl,(gap_end)
        ld bc,(gap_start)
        or a
        sbc hl,bc               ; gap size
        add hl,de               ; C if gap >= -d
        pop hl
        jr c,.shift
        pop bc
        jp err_oom
.shift: push hl                 ; d
        ex de,hl                ; DE = d
        ld hl,(buf_end)
        ld bc,(gap_end)
        or a
        sbc hl,bc
        ld b,h
        ld c,l                  ; BC = bytes after gap (>0)
        bit 7,d
        jr nz,.down
        ld hl,(buf_end)         ; d > 0: move up, LDDR
        dec hl
        push hl
        add hl,de
        ex de,hl
        pop hl
        lddr
        jr .adj
.down:  ld hl,(gap_end)         ; d < 0: move down, LDIR
        push hl
        add hl,de
        ex de,hl
        pop hl
        ldir
.adj:   pop de
        ld hl,(gap_end)
        add hl,de
        ld (gap_end),hl
        ld hl,(buf_end)
        add hl,de
        ld (buf_end),hl
        ld (hl),LF              ; sentinel
        pop bc
.copy:  ld (yank_len),bc
        ld hl,(buf_end)
        inc hl
        ex de,hl
        ld hl,(gap_end)
        ldir
        or a
        ret

; yank_lines / yank_chars: yank_set, remembering what kind of text
;   it is (p / P put lines or characters). C on out of memory.
yank_lines:
        call yank_set
        ret c
        xor a
        ld (yank_chr),a
        ret
yank_chars:
        call yank_set
        ret c
        ld a,1
        ld (yank_chr),a
        or a
        ret

;--------------------------------------------------------------
; line primitives (no line table: LF is searched when needed)
;--------------------------------------------------------------

; line_end: HL = offset -> HL = offset of the LF ending its line.
;   Preserves BC, DE.
line_end:
        push de
        push bc
        ld de,(buf_start)
        add hl,de               ; address if before gap
        ex de,hl
        ld hl,(gap_start)
        or a
        sbc hl,de               ; gap_start - addr
        jr c,.inpost
        jr z,.inpost
        ld b,h
        ld c,l
        ex de,hl
        ld a,LF
        cpir
        jr nz,.post0
        dec hl
        call ofs_hl
        jr .done
.inpost: ex de,hl               ; DE = gap_start - addr (<= 0)
        ld hl,(gap_end)
        or a
        sbc hl,de               ; address after gap
        jr .scan
.post0: ld hl,(gap_end)
.scan:  push hl
        ex de,hl
        ld hl,(buf_end)
        or a
        sbc hl,de
        inc hl                  ; include the sentinel
        ld b,h
        ld c,l
        pop hl
        ld a,LF
        cpir
        dec hl
        ld de,(gap_end)
        or a
        sbc hl,de
        ld de,(gap_start)
        add hl,de
        call ofs_hl
.done:  pop bc
        pop de
        ret

; next_line: HL = offset -> start of the following line.
next_line:
        call line_end
        inc hl
        ret

; line_start: HL = offset -> start of its line. Preserves BC, DE.
line_start:
        ld a,h
        or l
        ret z
        push de
        push bc
        dec hl
        ld de,(buf_start)
        add hl,de
        ex de,hl                ; DE = address if before gap
        ld hl,(gap_start)
        or a
        sbc hl,de
        jr z,.post
        jr nc,.pre
.post:  ex de,hl                ; DE = gap_start - addr (<= 0)
        ld hl,(gap_end)
        or a
        sbc hl,de               ; address after gap
        push hl
        ld de,(gap_end)
        or a
        sbc hl,de
        inc hl
        ld b,h
        ld c,l
        pop hl
        ld a,LF
        cpdr
        jr nz,.postnf
        inc hl
        inc hl
        ld de,(gap_end)
        or a
        sbc hl,de
        ld de,(gap_start)
        add hl,de
        call ofs_hl
        jr .done
.postnf: ld hl,(gap_start)
        call ofs_hl
        jr z,.done              ; nothing before gap -> 0
        ld b,h
        ld c,l
        ld hl,(gap_start)
        dec hl
        jr .prescan
.pre:   ex de,hl                ; HL = addr
        push hl
        call ofs_hl
        inc hl
        ld b,h
        ld c,l
        pop hl
.prescan:
        ld a,LF
        cpdr
        jr nz,.zero
        inc hl
        inc hl
        call ofs_hl
        jr .done
.zero:  ld hl,0
.done:  pop bc
        pop de
        ret

; cnt_lf: HL = address, BC = count, DE += number of LF. Destroys A, BC, HL.
cnt_lf:
        ld a,b
        or c
        ret z
        ld a,LF
.lp:    cpir
        ret nz
        inc de
        jp pe,.lp
        ret

; col_run: HL = address, BC = count, DE = the display column there -> DE =
;   the column after those bytes (1 byte = 1 column, TAB to the next multiple
;   of 8). Only the TABs are looked at (CPIR). Destroys A, BC, HL.
col_run:
        ld a,b
        or c
        ret z
        push bc
        ld a,TAB
        cpir
        ex (sp),hl              ; HL = the count before, (SP) = the address
        jr nz,.end              ; no TAB in the rest
        sbc hl,bc               ; (carry is clear: CPIR found it, A = (HL))
        dec hl                  ; bytes before the TAB
        add hl,de
        ld a,l
        or 7
        ld l,a
        inc hl
        ex de,hl
        pop hl
        jr col_run
.end:   add hl,de
        ex de,hl
        pop hl
        ret

; rng_run: HL = offset, BC = count, IX = cnt_lf / col_run: runs it over the
;   addresses of these bytes, in two parts if the gap is among them.
;   DE = the result (0 at the start). Destroys A, BC, HL.
rng_run:
        call ptr_of
        ex de,hl
        ld hl,(gap_start)
        or a
        sbc hl,de               ; bytes from there to the gap
        jr c,.one               ; it is after the gap
        ld a,c                  ; BC = count - HL
        sub l
        ld c,a
        ld a,b
        sbc a,h
        ld b,a
        jr c,.pre               ; the gap is not reached
        push bc                 ; the part after the gap
        ld b,h
        ld c,l
        ex de,hl
        ld de,0
        call .go
        pop bc
        ld hl,(gap_end)
.go:    jp (ix)
.pre:   add hl,bc               ; the count again
        ld b,h
        ld c,l
.one:   ex de,hl
        ld de,0
        jp (ix)

; lines_upto: HL = offset -> HL = number of LF in [0, offset).
;   Preserves BC. Destroys A, DE, IX.
;   Invariant: ln_num = the number of LF in [0, ln_off). The last answer is
;   kept there and only the bytes between it and the offset are counted (or
;   those from the start of the text, if they are fewer). Whatever changes the
;   text calls ln_touch first.
lines_upto:
        push bc
        ld ix,cnt_lf
        ex de,hl                ; DE = offset
        ld hl,(ln_off)
        or a
        sbc hl,de               ; HL = how far back it is
        jr c,.fwd
        call cmp_hl_de
        jr c,.back
        ld hl,0                 ; nearer to the start of the text
        ld (ln_off),hl
        ld (ln_num),hl
.fwd:   push de
        ex de,hl
        ld de,(ln_off)
        call len_bc             ; HL = ln_off, BC = the bytes up to the offset
        call rng_run
        ld hl,(ln_num)
        add hl,de
        jr .set
.back:  push de
        ld b,h
        ld c,l
        ex de,hl
        call rng_run
        ld hl,(ln_num)
        or a
        sbc hl,de
.set:   ld (ln_num),hl
        pop de
        ld (ln_off),de
        pop bc
        ret

; ln_touch: the text from offset HL on is about to change: ln_off must not
;   be beyond it. Without line numbers on the screen nothing is counted, it
;   starts again from 0. Preserves BC, DE, HL. Destroys A, IX.
ln_touch:
        push de
        ld de,(ln_off)
        call cmp_hl_de
        jr nc,.x
        ld a,(opt_nu)
        or a
        jr z,.z
        push hl
        call lines_upto
        pop hl
        jr .x
.z:     ld de,0
        ld (ln_off),de
        ld (ln_num),de
.x:     pop de
        ret

; col_of: HL = offset -> HL = display column. Destroys BC, DE, IX.
col_of:
        push hl
        call line_start
        pop de
        ld a,(k_nar)
        or a
        jr nz,.nar
        ex de,hl
        call len_bc             ; HL = line start, BC = bytes
        ld ix,col_run
        call rng_run
        ex de,hl
        ret
.nar:   ld bc,0
.lp:    call cmp_hl_de          ; kanji8: a pair is one column
        jr nc,.done
        push de
        call nar_step
        pop de
        jr nz,.lp
.done:  ld h,b
        ld l,c
        ret

; goto_col: HL = line start, DE = wanted column -> HL = offset of the
;   character covering that column (if the line is shorter: its last char, or
;   its LF in INSERT / REPLACE).
goto_col:
        push hl
        ld bc,0
        ld a,(k_nar)
        or a
        jr nz,.nar
.lp:    call char_at
        cp LF
        jr z,.eol
        call adv_col
        push hl
        ld h,b
        ld l,c
        scf
        sbc hl,de               ; newcol - want - 1
        pop hl
        jr nc,.done
        inc hl
        jr .lp
.eol:   pop de
        ld a,(mode)
        or a
        ret nz
        call cmp_hl_de
        ret z
        dec hl
        ret
.done:  pop de
        ret
.nar:   call char_at            ; kanji8: a pair is one column
        cp LF
        jr z,.eol
        push hl                 ; this character
        push de
        call nar_step           ; BC = the column after it
        pop de
        push hl
        ld h,b
        ld l,c
        scf
        sbc hl,de               ; after - want - 1
        pop hl
        jr nc,.nd               ; it covers the wanted column
        inc sp
        inc sp
        jr .nar
.nd:    pop hl
        pop de
        ret

; first_nb: HL = line start -> first non-blank (or its LF).
first_nb:
        call char_at
        cp ' '
        jr z,.n
        cp TAB
        ret nz
.n:     inc hl
        jr first_nb

; cclass: A = char -> A = 0 blank, 1 word char, 2 other.
cclass:
        cp 21h
        jr c,.blank
        cp 80h
        jr nc,.word
        cp '_'
        jr z,.word
        cp '0'
        jr c,.punct
        cp '9'+1
        jr c,.word
        and 0DFh
        cp 'A'
        jr c,.punct
        cp 'Z'+1
        jr c,.word
.punct: ld a,2
        ret
.word:  ld a,1
        ret
.blank: xor a
        ret
