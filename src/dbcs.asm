;==============================================================
; dbcs.asm - Shift_JIS 2-byte characters (kanji mode only)
;   In kanji mode a lead byte (81h-9Fh, E0h-FCh) followed by a trail
;   byte (40h-7Eh, 80h-FCh) on the same line is one character. In
;   text mode every byte is one character (MSX kana / graphics).
;==============================================================

; is_lead: A = byte. C if it is a Shift_JIS lead byte. Preserves A.
is_lead:
        cp 81h
        ccf
        ret nc
        cp 0A0h
        ret c
        cp 0E0h
        ccf
        ret nc
        cp 0FDh
        ret

; is_trail: A = byte. C if it can be a Shift_JIS trail byte. Preserves A.
is_trail:
        cp 40h
        ccf
        ret nc
        cp 7Fh
        ret c
        ret z                   ; 7Fh: NC (z set, carry clear)
        cp 0FDh
        ret

; clen_raw: HL = offset -> HL = offset of the next character, pairing a
;   lead byte with its trail byte. Destroys A.
clen_raw:
        call char_at
        inc hl
        call is_lead
        ret nc
        call char_at
        call is_trail
        ret nc
        inc hl
        ret

; char_next: HL = offset -> next character (1 byte outside kanji mode).
char_next:
        ld a,(is_kanji)
        or a
        jr nz,clen_raw
        inc hl
        ret

; char_start: HL = offset -> start of the character containing it.
;   Preserves BC, DE.
;   Only a byte that can be a trail byte is in doubt. The byte before the run
;   of lead bytes (81h-9Fh, E0h-FCh) in front of it is no lead byte, so a
;   character ends there; every lead byte is also a possible trail byte, so
;   the run is made of pairs from its start: an odd one out is ours. (LF is
;   not a lead byte: the run stays within the line.)
char_start:
        ld a,(is_kanji)
        or a
        ret z
        call char_at
        call is_trail
        ret nc
        push de
        ld d,h
        ld e,l
        call lead_run
        ld a,e
        sub l                   ; bit 0: the run is odd
        ex de,hl
        pop de
        rrca
        ret nc
        dec hl
        ret

; lead_run: HL = offset -> start of the run of lead bytes just before it (HL
;   itself if there is none). Preserves BC, DE.
lead_run:
        ld a,h
        or l
        ret z
        dec hl
        call char_at
        call is_lead
        jr c,lead_run
        inc hl
        ret

; class_st: HL = start of a character -> A = its cclass, 3 for a 2-byte one.
;   Preserves BC, DE, HL.
class_st:
        push hl
        call char_next
        ld a,l
        pop hl
        sub l
        cp 2
        ld a,3
        ret z
        call char_at
        jp cclass

; addr_off: HL = address of a text byte -> HL = its offset.
;   Preserves BC, DE.
addr_off:
        push de
        ld de,(gap_end)
        or a
        sbc hl,de
        jr c,.pre
        ld de,(gap_start)
        add hl,de
        jr .sub
.pre:   add hl,de
.sub:   call ofs_hl
        pop de
        ret

; v_bound: DE = address after the first byte of a match of patbuf.
;   Z if the match starts and ends on a character boundary.
v_bound:
        dec de
        ex de,hl
        call addr_off
        ld d,h
        ld e,l
        call char_start
        call cmp_hl_de
        ret nz
        ld a,(pat_len)
        ld c,a
        ld b,0
        ex de,hl
        add hl,bc
        ld d,h
        ld e,l
        call char_start
        jp cmp_hl_de
