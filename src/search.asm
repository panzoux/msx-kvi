;==============================================================
; search.asm - literal substring search with wrap-around
;   The gap is moved to the end so the text is contiguous; the first
;   pattern byte is located with CPIR/CPDR. The pattern never holds
;   LF and the text ends with LF, so a compare cannot run past it.
;==============================================================

k_slash: ld c,0
        ld a,'/'
        jr srch_cmd
k_quest: ld c,1
        ld a,'?'
srch_cmd:
        push bc
        call read_cmdline       ; B = length, C if cancelled
        pop de
        ret c
        ld a,e
        ld (srch_dir),a
        ld a,b
        or a
        jr z,k_n                ; empty: previous pattern
        ld (pat_len),a
        ld c,b
        ld b,0
        ld hl,cmdbuf
        ld de,patbuf
        ldir
k_n:    ld a,(srch_dir)
        jr do_search
k_N:    ld a,(srch_dir)
        xor 1
; do_search: A = 0 forward, 1 backward.
do_search:
        ld (sdir_tmp),a
        ld a,(pat_len)
        or a
        ld hl,msg_nopat
        jp z,set_msg
        call get_len
        ld a,h
        or l
        jr z,.nf
        push hl
        call move_gap           ; text is now contiguous
        pop de                  ; DE = len
        ld hl,(cursor)
        ld a,(sdir_tmp)
        or a
        jr nz,.back
        inc hl                  ; forward: [cur+1,len) then [0,cur+1)
        push hl
        ex de,hl
        or a
        sbc hl,de
        ld b,h
        ld c,l
        ld hl,(buf_start)
        add hl,de
        call seg_fwd
        pop bc
        jr nc,.found
        ld hl,(buf_start)
        call seg_fwd
        jr nc,.found
.nf:    ld hl,msg_notfound
        jp set_msg
.back:  push de                 ; backward: [0,cur) then [cur,len)
        push hl
        ld b,h
        ld c,l
        ld de,(buf_start)
        add hl,de
        dec hl
        call seg_bwd
        pop de                  ; DE = cur
        pop bc                  ; BC = len
        jr nc,.found
        ld h,b
        ld l,c
        or a
        sbc hl,de
        ld b,h
        ld c,l                  ; BC = len - cur
        ld hl,(buf_start)
        add hl,de
        add hl,bc
        dec hl                  ; last byte of the text
        call seg_bwd
        jr c,.nf
.found: call ofs_hl
        ld (cursor),hl
        jp clear_msg

; seg_fwd: HL = start address, BC = count -> NC, HL = match address.
seg_fwd:
        ld a,b
        or c
        scf
        ret z
        ld a,(patbuf)
        cpir
        scf
        ret nz
        call verify
        jr nz,seg_fwd
        dec hl
        or a
        ret

; seg_bwd: HL = start address (highest), BC = count -> NC, HL = match.
seg_bwd:
        ld a,b
        or c
        scf
        ret z
        ld a,(patbuf)
        cpdr
        scf
        ret nz
        inc hl
        inc hl
        call verify
        dec hl
        jr z,.hit
        dec hl
        jr seg_bwd
.hit:   or a
        ret

; verify: HL = address after a first-byte match. Z if the rest of
;   the pattern matches (in kanji mode also: the match starts and ends
;   between characters). Preserves HL, BC.
verify:
        push hl
        push bc
        ld a,(pat_len)
        dec a
        jr z,.ok
        ld b,a
        ld de,patbuf+1
.lp:    ld a,(de)
        cp (hl)
        jr nz,.ret
        inc hl
        inc de
        djnz .lp
.ok:    ld a,(is_kanji)
        or a
        jr z,.ret
        ld hl,2                 ; saved HL = address after the first byte
        add hl,sp
        ld e,(hl)
        inc hl
        ld d,(hl)
        call v_bound
.ret:   pop bc
        pop hl
        ret
