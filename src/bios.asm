;==============================================================
; bios.asm - MSX BIOS access
;   KEY_GET = getkey (CHGET), CHAR_PUT = putc (only used before the
;   editor screen exists, for fatal messages). Screen drawing is
;   done by display.asm / vdp.asm.
;==============================================================

; putc: A = character for CHPUT. Preserves BC, DE, HL.
putc:
        ld ix,CHPUT
; call_bios: IX = main ROM routine. BC/DE/HL/AF passed through.
;   IX, IY and the alternate registers are destroyed.
call_bios:
        ld iy,(EXPTBL-1)
        call CALSLT
        ei
        ret

; puts: HL = zero terminated string. HL ends after the 0.
puts:
        ld a,(hl)
        inc hl
        or a
        ret z
        call putc
        jr puts

; getkey: next key -> A. Preserves BC, DE, HL.
;   While a '.' replay is active the keys come from dot_buf (ESC
;   when it runs out). Keys are appended to cur_rec while rec_on.
getkey:
        push hl
        push de
        ld a,(rp_on)
        or a
        jr z,.live
        ld hl,rp_len
        ld a,(hl)
        or a
        ld a,ESC
        jr z,.rec
        dec (hl)
        ld hl,(rp_ptr)
        ld a,(hl)
        inc hl
        ld (rp_ptr),hl
        jr .rec
.live:  ld a,(je_ok)            ; MSX-JE: Ctrl+Space and conversion
        or a
        jr z,.cg
        ld a,(is_kanji)
        or a
        jr z,.cg
        push bc
        call je_pre
        pop bc
        jr c,.rec
.cg:    push bc                 ; CHGET shows the cursor at CSRX/CSRY
        ld ix,CHGET             ; while waiting only if CSRSW = 0
        call call_bios          ; (scr_init keeps it 0)
        pop bc
.rec:   call rec_key
        pop de
        pop hl
        ret

; rec_key: append A to cur_rec if recording. Preserves A, BC.
rec_key:
        push af
        ld a,(rec_on)
        or a
        jr z,.x
        ld a,(rec_len)
        cp REC_MAX
        jr c,.ok
        ld a,1                  ; too long: not repeatable
        ld (rec_ovf),a
        jr .x
.ok:    ld e,a
        inc a
        ld (rec_len),a
        ld d,0
        ld hl,cur_rec
        add hl,de
        pop af
        ld (hl),a
        ret
.x:     pop af
        ret

; scr_init: save console state, hide function keys and pick the screen:
;   the kanji screen (kanji.asm) when a kanji ROM is present and the text
;   has Shift_JIS, else 40 (MSX1) / 80 (MSX2+) column text.
scr_init:
        call k_defs
        ld a,(LINL40)
        ld (sv_linl40),a
        ld a,(SCRMOD)
        ld (sv_scrmod),a
        ld a,(CNSDFG)
        ld (sv_cnsdfg),a
        ld a,(CSRSW)
        ld (sv_csrsw),a
        ld a,(k_ok)
        or a
        jr nz,.k
        ld a,(vf_slot)          ; no kanji ROM: the 12-dot font will do
        inc a
        jr z,.txt
.k:     call k_scan
        jr z,.txt
        ld ix,ERAFNK
        call call_bios
        call k_auto
        jr .cs
.txt:   call scr_text
.cs:    xor a
        ld (CSRSW),a            ; CHGET draws the cursor only if 0
        ret

; scr_text: initialise the text screen (also after leaving kanji).
scr_text:
        ld a,(is_msx2)
        or a
        ld a,40
        jr z,.w
        ld a,80
.w:     ld (LINL40),a
        ld ix,INITXT
        call call_bios
        ld ix,ERAFNK
        call call_bios
        ld a,(LINLEN)
        ld (scr_w),a
        ld (vstride),a
        ld a,(CRTCNT)
        ld (scr_h),a
        dec a
        ld (txt_rows),a
        jp vdp_init

; set_width: A = columns. Re-init the text screen (":set columns=").
;   INITXT reloads the font over the VRAM undo store, so undo is dropped.
set_width:
        ld (LINL40),a
        ld ix,INITXT
        call call_bios
        ld ix,ERAFNK
        call call_bios
        ld a,(LINLEN)
        ld (scr_w),a
        cp 41
        ld a,40
        jr c,.s
        ld a,80
.s:     ld (vstride),a
        xor a
        ld (u_valid),a
        call vdp_init
        ; the BIOS centres a narrow screen: find where (1,1) really is
        ld hl,0101h
        call posit
        ld a,'#'
        call putc
        ld hl,(vnam)
        ld de,rowbuf
        ld bc,80
        push hl
        call vram_get
        pop hl
        ld de,rowbuf
        ld a,'#'
.f:     ex de,hl
        cp (hl)
        ex de,hl
        jr z,.fd
        inc hl
        inc de
        jr .f
.fd:    ld (vnam),hl
        jp set_full

; scr_exit: restore console state saved by scr_init.
scr_exit:
        call je_release
        ld a,(sv_csrsw)
        ld (CSRSW),a
        ld a,(is_kanji)
        or a
        call nz,kv_off
        ld a,(sv_linl40)
        ld (LINL40),a
        ld a,(sv_scrmod)
        or a
        ld ix,INITXT
        jr z,.t
        ld ix,INIT32
.t:     call call_bios
        ld a,(sv_cnsdfg)
        or a
        ret z
        ld ix,DSPFNK
        jp call_bios

; set_csr: H = column, L = row (1-based) for the cursor CHGET shows.
set_csr:
        ld a,(is_kanji)
        or a
        jp nz,kv_csr
        ld a,h
        ld (CSRX),a
        ld a,l
        ld (CSRY),a
        ret
posit:  ld ix,POSIT
        jp call_bios
