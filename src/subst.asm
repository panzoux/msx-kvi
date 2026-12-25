;==============================================================
; subst.asm - ":s/old/new/[g]" and ":%s/old/new/[g]"
;   Literal text only (same matcher as '/'); a match never spans
;   lines because the pattern holds no LF. An empty old text means
;   the previous search pattern, which the command also sets.
;
;   The range is made to start at the gap, so the text after the gap
;   is contiguous and is walked front to back: the bytes before each
;   match move to before the gap, the match is dropped by advancing
;   gap_end and the new text is copied in at gap_start. A first pass
;   only counts the matches, so "out of memory" changes nothing and
;   the span from the first to the last match can be kept for undo.
;==============================================================

c_pct:  ld a,(hl)
        cp 's'
        jp nz,bad_cmd
        inc hl
        ld a,1
        jr sub_parse
c_s:    ld a,(hl)
        cp 'e'
        jp z,c_set              ; ":set"
        xor a
sub_parse:
        ld (sub_all),a
        xor a
        ld (sub_g),a
        ld a,(hl)
        cp '/'
        jp nz,bad_cmd
        inc hl
        ld (sub_pat),hl
        ld b,0
.p:     ld a,(hl)
        or a
        jp z,bad_cmd            ; no replacement part
        cp '/'
        jr z,.pe
        inc hl
        inc b
        jr .p
.pe:    ld a,b
        ld (sub_plen),a
        inc hl
        ld (sub_rep),hl
        ld c,0
.r:     ld a,(hl)
        or a
        jr z,.re
        cp '/'
        jr z,.fl
        inc hl
        inc c
        jr .r
.fl:    inc hl
        ld a,(hl)
        cp 'g'
        jr nz,.re
        ld (sub_g),a
        inc hl
.re:    ld a,c
        ld (sub_rlen),a
        call end_check
        jp nz,bad_cmd
        ld a,(sub_plen)
        or a
        jr nz,.cp
        ld a,(pat_len)          ; "s//new/": previous pattern
        or a
        ld hl,msg_nopat
        jp z,set_msg
        jr do_sub
.cp:    ld (pat_len),a
        ld c,a
        ld b,0
        ld hl,(sub_pat)
        ld de,patbuf
        ldir

do_sub:
        ld a,(sub_rlen)         ; growth per match
        ld hl,pat_len
        sub (hl)
        jr nc,.d
        xor a
.d:     ld l,a
        ld h,0
        ld (sub_dlt),hl
        ld a,(sub_all)
        or a
        jr nz,.all
        ld hl,(cursor)          ; current line
        call line_start
        push hl
        call next_line
        pop de
        or a
        sbc hl,de
        ex de,hl                ; HL = start, DE = length
        jr .go
.all:   call get_len
        ex de,hl
        ld hl,0
.go:    call ln_touch
        push de
        call move_gap           ; range starts at the gap
        pop de
        ld hl,(gap_end)
        ld (sub_cur),hl
        add hl,de
        ld (sub_end),hl
        ld hl,0
        ld (sub_n),hl
        ld (sub_need),hl

        ; pass 1: count
.cnt:   call sub_find
        jr c,.cdone
        ld (sub_last),hl
        ld de,(sub_n)
        ld a,d
        or e
        jr nz,.nf
        ld (sub_first),hl
.nf:    inc de
        ld (sub_n),de
        ex de,hl                ; DE = match
        ld hl,(sub_need)
        ld bc,(sub_dlt)
        add hl,bc
        jp c,err_oom
        ld (sub_need),hl
        ex de,hl
        call sub_adv
        jr .cnt
.cdone: ld hl,(sub_n)
        ld a,h
        or l
        ld hl,msg_notfound
        jp z,set_msg
        ld hl,(gap_end)
        ld de,(gap_start)
        or a
        sbc hl,de
        ld de,(sub_need)
        call cmp_hl_de
        jp c,err_oom

        ; undo: keep the old text from the first to the last match
        ld hl,(sub_first)
        call sub_skip
        call u_prep
        jr z,.nu
        xor a
        ld (u_first),a
        ld hl,(gap_start)
        call ofs_hl
        ld (u_off),hl
        ld hl,(sub_last)
        ld a,(pat_len)
        ld e,a
        ld d,0
        add hl,de
        ld de,(gap_end)
        or a
        sbc hl,de
        ld b,h
        ld c,l
        ld hl,(gap_end)
        call u_append
.nu:
        ; pass 2: replace
        ld hl,(gap_end)
        ld (sub_cur),hl
.ap:    call sub_find
        jr c,.fin               ; (a replaced character can shift boundaries)
        call sub_skip
        ld hl,(gap_end)
        ld a,(pat_len)
        ld e,a
        ld d,0
        add hl,de
        ld (gap_end),hl         ; the old text is dropped
        ld a,(sub_rlen)
        or a
        jr z,.nor
        ld c,a
        ld b,0
        ld hl,(sub_rep)
        ld de,(gap_start)
        ldir
        ld (gap_start),de
.nor:   ld hl,(gap_end)
        call sub_nx
        ld hl,(sub_n)
        dec hl
        ld (sub_n),hl
        ld a,h
        or l
        jr nz,.ap
.fin:   ld hl,(gap_start)       ; end of the changed region
        call ofs_hl
        push hl
        ld de,(u_off)
        or a
        sbc hl,de
        ld (u_new),hl
        call set_modified
        pop hl
        call line_start
        ld (cursor),hl
        jp set_full

; sub_find: search [sub_cur, sub_end). NC: HL = match address.
sub_find:
        ld hl,(sub_end)
        ld de,(sub_cur)
        call len_bc
        jp nc,seg_fwd           ; BC = 0: C
        scf
        ret

; sub_adv: HL = address of a match -> sub_cur = where to go on: after
;   the match, or (without 'g') after the end of its line.
sub_adv:
        ld a,(pat_len)
        ld e,a
        ld d,0
        add hl,de
; sub_nx: HL = address after a match (see sub_adv).
sub_nx: ld a,(sub_g)
        or a
        jr nz,.st
        ld de,(sub_end)
        ex de,hl
        call len_bc
        ld a,LF
        cpir                    ; the range ends with a LF
.st:    ld (sub_cur),hl
        ret

; sub_skip: HL = address in the text after the gap. The bytes before
;   it move to before the gap.
sub_skip:
        ld de,(gap_end)
        or a
        sbc hl,de
        ret z
        ld b,h
        ld c,l
        add hl,de               ; HL = target, DE = old gap_end
        ld (gap_end),hl
        ex de,hl
        ld de,(gap_start)
        ldir
        ld (gap_start),de
        ret
