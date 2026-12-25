;==============================================================
; vftest.asm - VFTEST.COM: runs vf_find and vf_glyph (src/vfont.asm) for
;   the tests (tests/run_tests.py, "vfont_*"). The test patches the request
;   table in the .COM before it goes on the disk, runs it, and reads the
;   results from memory (addresses from build/vftest.sym).
;   build: see build.sh
;
;   1. vf_find -> res_slot; port A8h and FFFFh -> snap (0, 1)
;   2. req_n requests (B = height, D = ku, E = ten / code; req_tab) ->
;      res_tab: per request the carry (0 / 1) and the 18 bytes of vf_buf
;   3. if do_sweep: every code (the 256 1-byte codes, then ku 1-94 x ten
;      1-94) at 12 and at 8 dots: a Fletcher style checksum over the carry
;      byte and the glyph bytes -> sw_res (s1, s2 words; 12 dots, then 8)
; (after 3: port A8h and FFFFh again -> snap (2, 3); vf_find again -> res_slot2)
;   4. if bench_n: bench_n times the first request; the JIFFY ticks that took
;      -> bench_t
;   phase = 1 after 2, 2 after 3, 3 after 4; then it loops.
;==============================================================
        INCLUDE "../src/defs.asm"

MAXREQ  equ 64
JIFFY   equ 0FC9Eh

        OUTPUT "../build/vftest.com"
        ORG 0100h

start:  ld sp,(TPATOP)
        in a,(0A8h)             ; the slot layout, to see that it comes back
        ld (snap),a
        ld a,(0FFFFh)           ; (a subslot register of the page 3 slot, inverted, if it is expanded)
        ld (snap+1),a
        call vf_find
        ld a,(vf_slot)
        ld (res_slot),a
        ld a,(req_n)
        or a
        jr z,.sw
        ld (cnt),a
        ld hl,req_tab
        ld (rp),hl
        ld hl,res_tab
        ld (wp),hl
.rq:    ld hl,(rp)
        ld b,(hl)
        inc hl
        ld d,(hl)
        inc hl
        ld e,(hl)
        inc hl
        ld (rp),hl
        call vf_glyph
        ld a,0
        rla                     ; carry -> 0 / 1
        ld hl,(wp)
        ld (hl),a
        inc hl
        ex de,hl
        ld hl,vf_buf
        ld bc,18
        ldir
        ld (wp),de
        ld hl,cnt
        dec (hl)
        jr nz,.rq
.sw:    ld a,1
        ld (phase),a
        ld a,(do_sweep)
        or a
        jr z,.bn
        ld a,12
        call sweep
        ld hl,(s1)
        ld (sw_res),hl
        ld hl,(s2)
        ld (sw_res+2),hl
        ld a,8
        call sweep
        ld hl,(s1)
        ld (sw_res+4),hl
        ld hl,(s2)
        ld (sw_res+6),hl
.bn:    in a,(0A8h)
        ld (snap+2),a
        ld a,(0FFFFh)
        ld (snap+3),a
        call vf_find            ; the banks are back at 0, or the header is not there
        ld a,(vf_slot)
        ld (res_slot2),a
        ld a,2
        ld (phase),a
        ld hl,(bench_n)
        ld a,h
        or l
        jr z,.end
        ld hl,(JIFFY)
        ld (j0),hl
.bl:    ld hl,req_tab
        ld b,(hl)
        inc hl
        ld d,(hl)
        inc hl
        ld e,(hl)
        call vf_glyph
        ld hl,(bench_n)
        dec hl
        ld (bench_n),hl
        ld a,h
        or l
        jr nz,.bl
        ld hl,(JIFFY)
        ld de,(j0)
        or a
        sbc hl,de
        ld (bench_t),hl
.end:   ld a,3
        ld (phase),a
.wt:    halt
        jr .wt

; sweep: A = height -> s1, s2
sweep:  ld (s_h),a
        ld hl,0
        ld (s1),hl
        ld (s2),hl
        xor a
        ld (s_d),a
        ld (s_e),a
        ld a,(s_h)
        cp 12
        ld a,18                 ; bytes a glyph: 18 / 12
        jr z,.m
        ld a,12
.m:     ld (s_n),a
.sc:    ld a,(s_h)
        ld b,a
        ld a,(s_d)
        ld d,a
        ld a,(s_e)
        ld e,a
        call vf_glyph
        ld a,0
        rla
        call fl
        ld hl,vf_buf
        ld a,(s_n)
        ld b,a
.lp:    push bc
        push hl
        ld a,(hl)
        call fl
        pop hl
        inc hl
        pop bc
        djnz .lp
        ld a,(s_d)
        or a
        jr nz,.ku
        ld a,(s_e)             ; 1-byte codes 00h-FFh
        inc a
        ld (s_e),a
        jr nz,.sc
        ld a,1                 ; then ku 1 ten 1
        ld (s_d),a
        ld (s_e),a
        jr .sc
.ku:    ld a,(s_e)
        inc a
        cp 95
        jr c,.sv
        ld a,(s_d)
        inc a
        cp 95
        ret z
        ld (s_d),a
        ld a,1
.sv:    ld (s_e),a
        jr .sc

; fl: A = byte: s1 += A, s2 += s1 (16 bits)
fl:     ld c,a
        ld b,0
        ld hl,(s1)
        add hl,bc
        ld (s1),hl
        ld de,(s2)
        add hl,de
        ld (s2),hl
        ret

        INCLUDE "../src/vfont.asm"
        INCLUDE "../src/kfont.asm"     ; vf_tgk, vf_tbank (the msx-tgkrom cartridge's font)
k_cart:   db 0                  ; (kfont.asm's 16x16 part, unused here)
k_cptr:   dw 0
k_dvars:  ds K_DVARS_SIZE

; the data the test reads / patches
req_n:    db 0
do_sweep: db 0
bench_n:  dw 0
req_tab:  ds 3*MAXREQ
res_slot: db 0
res_slot2: db 0
snap:     ds 4
res_tab:  ds 19*MAXREQ
sw_res:   ds 8
bench_t:  dw 0
phase:    db 0
; variables
cnt:      db 0
rp:       dw 0
wp:       dw 0
j0:       dw 0
s_h:      db 0
s_d:      db 0
s_e:      db 0
s_n:      db 0
s1:       dw 0
s2:       dw 0
vf_vars:  ds VF_VARS_SIZE
          ASSERT vf_vars+VF_VARS_SIZE <= 4000h
          OUTEND
