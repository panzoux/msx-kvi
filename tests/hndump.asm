;==============================================================
; hndump.asm - HNDUMP.COM: a diagnostic for HAL NOTE on a real MSX (MSX-DOS1). It finds the cartridge
;   (vfont.asm's vf_find), maps 8KB banks to 4000h-5FFFh (vf_open, vf_bank), copies each to RAM (8000h) and
;   writes it to disk with FCB calls. It prints the slot, the glyphs ku 4 ten 10 and ku 4 ten 2 (hiragana o and a)
;   as VI reads them (12x8: 12 bytes, 12x12: 18) and, for each file, SUM (the sum of the bytes) and F2 (the sum of
;   the running sums), 16 bits, in hex.
;
;   HNDUMP                  banks 17h 7Ah 7Bh 7Fh, a file of 8KB each: HN17.BIN ...
;   HNDUMP 7A 40 ...        these banks (2 hex digits each), HNnn.BIN
;   HNDUMP 00-7F            a range: 64KB files, one for each 8 banks (the range is rounded out to whole files):
;                           HNB0.BIN = banks 00-07 ... HNBF.BIN = 78-7F. The tokens can be mixed (up to 16).
;   A disk too full for the next file: HNDUMP deletes the half-written file, says which range is left and stops;
;   run it again on a new disk (HNDUMP 38-7F). tools/hnjoin.py puts the files together on the PC.
;   build: see build.sh (build/hndump.com)
;==============================================================
        INCLUDE "../src/defs.asm"

MAXI    equ 16                  ; items
BUF     equ 8000h               ; the 8KB of a bank (page 2: page 1 is the cartridge while it is copied)

        OUTPUT "../build/hndump.com"
        ORG 0100h

start:  ld sp,(TPATOP)
        ld hl,(TPATOP)
        ld de,BUF+2000h
        or a
        sbc hl,de
        jr nc,.mem
        ld de,m_mem
        call puts
        jp 0
.mem:   call parse
        ld de,m_title
        call puts
        call vf_find
        ld a,(vf_slot)
        inc a
        jr nz,.f
        ld de,m_none
        call puts
        jp 0
.f:     ld de,m_slot
        call puts
        ld a,(vf_slot)
        and 3
        call hexd
        ld a,(vf_slot)
        bit 7,a
        jr z,.ns
        ld a,'-'
        call putc
        ld a,(vf_slot)
        rrca
        rrca
        and 3
        call hexd
.ns:    call crlf
        ld hl,gl
        ld b,4
.g:     push bc
        call glyph
        pop bc
        djnz .g
        ld hl,items
.it:    ld c,(hl)               ; the type: 0 a bank, 1 a file of 8 banks
        inc hl
        ld a,(hl)               ; the bank, or the file number
        inc hl
        push hl
        bit 0,c
        jr nz,.fl
        call dump
        jr .nx
.fl:    call dumpf
.nx:    pop hl
        ld a,(nitems)
        dec a
        ld (nitems),a
        jr nz,.it
        ld de,m_done
        call puts
        jp 0

; glyph: HL = an entry of gl (height, ku, ten, the address of the text) -> prints the text and the glyph's bytes;
;   HL = the next entry
glyph:  ld a,(hl)
        ld (gh),a
        inc hl
        ld d,(hl)
        inc hl
        ld e,(hl)
        inc hl
        ld c,(hl)
        inc hl
        ld b,(hl)
        inc hl
        push hl                 ; the next entry
        push bc                 ; the text
        ld a,(gh)
        ld b,a
        call vf_glyph           ; HL = vf_buf
        pop de
        push hl
        call puts
        pop hl
        ld b,12
        ld a,(gh)
        cp 12
        jr nz,.p
        ld b,18
.p:     ld a,(hl)
        inc hl
        push hl
        push bc
        call hex
        pop bc
        pop hl
        djnz .p
        call crlf
        pop hl
        ret

; parse: the command tail -> items (type, value), nitems. Default: the banks 17h 7Ah 7Bh 7Fh.
;   A token is 2 hex digits (a bank) or 2 digits, '-', 2 digits (the files of 8 banks from the first one's to the last one's).
parse:  ld hl,def
        ld de,items
        ld bc,8
        ldir
        ld a,4
        ld (nitems),a
        ld hl,CMDTAIL
        ld b,(hl)
        inc hl
        ld de,items
        ld c,0                  ; items read
.t:     ld a,b
        or a
        jr z,.e
        ld a,(hl)
        inc hl
        dec b
        cp ' '
        jr z,.t
        call hex2               ; A = the first bank (HL, B moved on)
        jr c,.e
        ld (tmp),a
        ld a,b
        or a
        jr z,.one
        ld a,(hl)
        cp '-'
        jr nz,.one
        inc hl
        dec b
        ld a,b
        or a
        jr z,.e
        ld a,(hl)
        inc hl
        dec b
        call hex2
        jr c,.e
        ld iyl,a                ; the last bank
        ld a,(tmp)
        rrca
        rrca
        rrca
        and 1Fh                 ; the first file
        ld iyh,a
        ld a,iyl
        rrca
        rrca
        rrca
        and 1Fh                 ; the last file
        ld iyl,a
.rg:    ld a,c
        cp MAXI
        jr z,.e
        ld a,1
        ld (de),a
        inc de
        ld a,iyh
        ld (de),a
        inc de
        inc c
        ld a,iyh
        cp iyl
        jr z,.t
        inc iyh
        jr .rg
.one:   ld a,c
        cp MAXI
        jr z,.e
        xor a
        ld (de),a
        inc de
        ld a,(tmp)
        ld (de),a
        inc de
        inc c
        jr .t
.e:     ld a,c
        or a
        ret z
        ld (nitems),a
        ret

; hex2: A = the first hex digit (just read from HL, B left), the second from HL -> A = the byte, or carry
hex2:   call nib
        ret c
        add a,a
        add a,a
        add a,a
        add a,a
        ld (tmp2),a
        ld a,b
        or a
        scf
        ret z
        ld a,(hl)
        inc hl
        dec b
        call nib
        ret c
        push hl
        ld hl,tmp2
        or (hl)
        pop hl
        or a
        ret

; nib: A = a character -> A = 0-15, or carry
nib:    cp '0'
        ret c
        cp '9'+1
        jr nc,.l
        sub '0'
        or a
        ret
.l:     and 0DFh
        cp 'A'
        ret c
        cp 'G'
        jr nc,.b
        sub 'A'-10
        or a
        ret
.b:     scf
        ret

; readbank: A = a bank -> BUF (the 8KB)
readbank:
        push af
        call vf_open
        pop af
        call vf_bank
        ld hl,4000h
        ld de,BUF
        ld bc,2000h
        ldir
        jp vf_close

; sumbuf: BUF into the checksums sum1, sum2 (16 bits each)
sumbuf: ld hl,BUF
        ld bc,2000h
        ld de,(sum1)
        ld ix,(sum2)
.s:     ld a,(hl)
        add a,e
        ld e,a
        jr nc,.n
        inc d
.n:     add ix,de
        inc hl
        dec bc
        ld a,b
        or c
        jr nz,.s
        ld (sum1),de
        ld (sum2),ix
        ret

; sums: prints SUM= and F2= of sum1, sum2
sums:   ld de,m_sum
        call puts
        ld hl,(sum1)
        call hexw
        ld de,m_f2
        call puts
        ld hl,(sum2)
        jp hexw

; mkfcb: HL = the name (12 bytes) -> fcb, the rest zero
mkfcb:  ld de,fcb
        ld bc,12
        ldir
        ld b,FCB_SIZE-12
        xor a
.z:     ld (de),a
        inc de
        djnz .z
        ret

; wrbuf: BUF (64 records of 128 bytes) to the file of fcb -> NZ on an error (the disk is full)
wrbuf:  ld hl,BUF
        ld b,64
.w:     push hl
        push bc
        ex de,hl
        ld c,F_SETDMA
        call BDOS
        ld de,fcb
        ld c,F_WRITE
        call BDOS
        pop bc
        pop hl
        or a
        ret nz
        ld de,128
        add hl,de
        djnz .w
        ret

; dump: A = a bank -> HNnn.BIN
dump:   ld (bank),a
        ld de,m_bank
        call puts
        ld a,(bank)
        call hex
        ld hl,0
        ld (sum1),hl
        ld (sum2),hl
        ld a,(bank)
        call readbank
        call sumbuf
        call sums
        ld de,m_file
        call puts
        ld a,(bank)
        call hex
        ld de,m_bin
        call puts
        ld hl,tpl
        call mkfcb
        ld a,(bank)
        rrca
        rrca
        rrca
        rrca
        call dig
        ld (fcb+3),a
        ld a,(bank)
        call dig
        ld (fcb+4),a
        ld de,fcb
        ld c,F_CREATE
        call BDOS
        or a
        jp nz,full
        call wrbuf
        jp nz,full
        ld de,fcb
        ld c,F_CLOSE
        call BDOS
        or a
        jp nz,full
        ld de,m_ok
        jp puts

; dumpf: A = a file number 0-0Fh -> HNBn.BIN, banks 8 * n ... 8 * n + 7
dumpf:  ld (grp),a
        add a,a
        add a,a
        add a,a
        ld (bank),a
        ld hl,0
        ld (sum1),hl
        ld (sum2),hl
        ld de,m_hnb
        call puts
        ld a,(grp)
        call hexd
        ld de,m_bin
        call puts
        ld hl,tplb
        call mkfcb
        ld a,(grp)
        call dig
        ld (fcb+4),a
        ld de,fcb
        ld c,F_CREATE
        call BDOS
        or a
        jp nz,full
        ld b,8
.b:     push bc
        ld a,(bank)
        call readbank
        call sumbuf
        call wrbuf
        pop bc
        jp nz,full
        ld hl,bank
        inc (hl)
        djnz .b
        ld de,fcb
        ld c,F_CLOSE
        call BDOS
        or a
        jp nz,full
        ld de,m_banks
        call puts
        ld a,(grp)
        add a,a
        add a,a
        add a,a
        call hex
        ld a,'-'
        call putc
        ld a,(bank)
        dec a
        call hex
        call sums
        ld de,m_ok2
        jp puts

; full: a write failed: the half-written file is deleted, and what is left is said. Stops.
full:   ld de,fcb
        ld c,F_CLOSE
        call BDOS
        ld de,fcb
        ld c,F_DELETE
        call BDOS
        ld de,m_full
        call puts
        ld a,(bank)
        and 0F8h
        call hex
        ld de,m_full2
        call puts
        jp 0

; --- output (BDOS) ---
puts:   ld c,9
        jp BDOS
putc:   push af
        push bc
        push de
        push hl
        ld e,a
        ld c,2
        call BDOS
        pop hl
        pop de
        pop bc
        pop af
        ret
crlf:   ld a,13
        call putc
        ld a,10
        jp putc
hexw:   ld a,h
        call hex
        ld a,l
hex:    push af
        rrca
        rrca
        rrca
        rrca
        call hexd
        pop af
hexd:   and 0Fh
        call dig
        jp putc
dig:    and 0Fh
        add a,90h
        daa
        adc a,40h
        daa
        ret

        INCLUDE "../src/vfont.asm"
        INCLUDE "../src/kfont.asm"     ; (vfont.asm calls into it)
k_cart:   db 0
k_cptr:   dw 0
k_dvars:  ds K_DVARS_SIZE

m_title: db "HNDUMP: HAL NOTE bank dump",13,10,"$"
m_none:  db "no HAL NOTE (or MSXView font cartridge) found",13,10,"$"
m_mem:   db "not enough memory (needs the TPA up to A000h)",13,10,"$"
m_slot:  db "slot $"
m_bank:  db "bank $"
m_hnb:   db "HNB$"
m_banks: db "  banks $"
m_ok2:   db " ok",13,10,"$"
m_full:  db 13,10,"DISK FULL (or a write error); the half file is deleted.",13,10,"Done up to the bank before $"
m_full2: db ".",13,10,"Run HNDUMP aa-7F on a new disk, aa = that bank.",13,10,"$"
m_sum:   db "  SUM=$"
m_f2:    db " F2=$"
m_file:  db "  -> HN$"
m_bin:   db ".BIN $"
m_ok:    db "ok",13,10,"$"
m_err:   db "DISK ERROR",13,10,"$"
m_done:  db "done",13,10,"$"
m_o8:    db "12x8  ku4 ten10: $"
m_a8:    db "12x8  ku4 ten 2: $"
m_o12:   db "12x12 ku4 ten10: $"
m_a12:   db "12x12 ku4 ten 2: $"
gl:      db 8,4,10
         dw m_o8
         db 8,4,2
         dw m_a8
         db 12,4,10
         dw m_o12
         db 12,4,2
         dw m_a12
def:     db 0,17h,0,7Ah,0,7Bh,0,7Fh
tpl:     db 0,"HN00    BIN"
tplb:    db 0,"HNB0    BIN"
items:   ds 2*MAXI
nitems:  db 0
grp:     db 0
sum1:    dw 0
sum2:    dw 0
tmp2:    db 0
bank:    db 0
gh:      db 0
tmp:     db 0
fcb:     ds FCB_SIZE
vf_vars: ds VF_VARS_SIZE
         ASSERT vf_vars+VF_VARS_SIZE <= 4000h
         OUTEND
