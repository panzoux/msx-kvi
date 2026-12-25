;==============================================================
; dos.asm - MSX-DOS1 BDOS access, FCB handling, file names
;   A "name" is 12 bytes: drive (0=default,1=A:..), 8 name, 3 ext
;==============================================================

; bdos: C = function, DE = parameter. A = result. All regs destroyed.
bdos:
        xor a
        ld (INTFLG),a           ; discard pending Ctrl-STOP
        jp BDOS

; make_fcb: HL = name, DE = FCB. Copies the name, zeroes the rest.
make_fcb:
        ld bc,12
        ldir
        ld b,FCB_SIZE-12
        xor a
.z:     ld (de),a
        inc de
        djnz .z
        ret

; dos_fcb: HL = name, C = function. Builds fcb and calls BDOS.
;   Z if A = 0 (success).
dos_fcb:
        push bc
        ld de,fcb
        call make_fcb
        pop bc
dos_fcb_again:
        ld de,fcb
        call bdos
        or a
        ret

; do_rename: HL = old name, DE = new name. Z on success.
do_rename:
        push de
        ld de,fcb
        call make_fcb
        pop hl
        inc hl                  ; skip drive byte of new name
        ld de,fcb+FCB_NEW
        ld bc,11
        ldir
        ld c,F_RENAME
        jr dos_fcb_again

; file_exists: HL = name. Z if the file exists.
file_exists:
        ld c,F_OPEN
        call dos_fcb
        ret nz
        ld c,F_CLOSE
        call dos_fcb_again
        xor a
        ret

; parse_name: HL = text, DE = name buffer. C on error.
;   HL returns pointing after the name.
parse_name:
        push de
        pop ix
        xor a
        ld (de),a
        ld b,11
        ld a,' '
.f:     inc de
        ld (de),a
        djnz .f
        inc hl
        ld a,(hl)
        dec hl
        cp ':'
        jr nz,.name
        ld a,(hl)
        call upcase
        sub 'A'-1
        jr c,.bad
        jr z,.bad
        cp 9
        jr nc,.bad
        ld (ix+0),a
        inc hl
        inc hl
.name:  push ix
        pop de
        inc de
        ld b,8
        call .field
        ret c
        ld a,(ix+1)
        cp ' '
        jr z,.bad               ; empty name
        ld a,(hl)
        cp '.'
        jr nz,.ok
        inc hl
        push ix
        pop de
        ld a,9
        add a,e
        ld e,a
        jr nc,.e
        inc d
.e:     ld b,3
        call .field
        ret c
        ld a,(hl)
        cp '.'
        jr z,.bad
.ok:    or a
        ret
.bad:   scf
        ret
; copy up to B chars to (DE); stop at 0, ' ', '.'; extra chars dropped
.field: ld a,(hl)
        or a
        ret z
        cp ' '
        jr z,.fend
        cp '.'
        jr z,.fend
        call upcase
        call badchar
        ret c
        inc hl
        inc b
        dec b
        jr z,.field
        ld (de),a
        inc de
        dec b
        jr .field
.fend:  or a
        ret

; badchar: C if A may not appear in a file name.
badchar:
        cp 21h
        ret c
        cp 7Fh
        scf
        ret z
        push hl
        push bc
        ld hl,badtab
        ld bc,badtab_end-badtab
        cpir
        pop bc
        pop hl
        scf
        ret z
        or a
        ret

badtab: db "*?:,;=+/\\\"[]<>|"
badtab_end:

; upcase: A = char -> uppercase ASCII letter.
upcase:
        cp 'a'
        ret c
        cp 'z'+1
        ret nc
        sub 20h
        ret

; fmt_name: HL = name, DE = output. DE advanced (no terminator).
fmt_name:
        ld a,(hl)
        inc hl
        or a
        jr z,.nm
        add a,'A'-1
        ld (de),a
        inc de
        ld a,':'
        ld (de),a
        inc de
.nm:    ld b,8
        call .cp
        ld a,(hl)
        cp ' '
        ret z
        ld a,'.'
        ld (de),a
        inc de
        ld b,3
.cp:    ld a,(hl)
        inc hl
        cp ' '
        jr z,.sk
        ld (de),a
        inc de
.sk:    djnz .cp
        ret
