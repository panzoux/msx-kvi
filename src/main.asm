;==============================================================
; VI.COM - minimal vi for MSX-DOS1 (Z80)
;   build: tools/sjasmplus src/main.asm  (see build.sh)
;==============================================================
        INCLUDE "defs.asm"

        OUTPUT "../build/vi.com"
        ORG 0100h

start:
        ld sp,(TPATOP)
        ld hl,bss_start         ; clear workspace
        ld de,bss_start+1
        ld bc,bss_end-bss_start-1
        ld (hl),0
        ldir
        call hw_detect          ; MSX version, VDP ports, kanji ROM
        ; text area: bss_end .. mem_top - stack - guard - sentinel
        ; (- the kanji engine block above it, page aligned, if any).
        ; mem_top is the end of the TPA, or lower when a resident MSX-JE FEP
        ; has told us where it sits (je.asm).
        call mem_top
        ld de,STACK_SIZE+GUARD+1
        or a
        sbc hl,de
        ld a,(k_ok)
        or a
        jr nz,.kr
        ld a,(vf_slot)          ; no kanji ROM: the MSXView font still needs the GRAPHIC2
        inc a                   ;   row image (MSX1), or the SCREEN 6 block (MSX2 and later)
        jr z,.nk
        jr .kr
.kr:    ld de,ENG_SIZE
        ld b,ENG_PAGES
        ld a,(is_msx2)
        or a
        jr nz,.e2
.g2:    ld de,G2_SIZE           ; MSX1: only the GRAPHIC2 row image
        ld b,G2_PAGES
        ld a,(vf_slot)          ; with the MSXView font: the 12-dot screen kh=12 needs more
        inc a
        jr z,.e2
        ld de,G2_SIZE12
        ld b,G2_PAGES12
.e2:    ld a,b
        ld (k_pages),a
        ld a,(je_ok)
        or a
        jr z,.nj
        push hl
        ld hl,(je_size)         ; MSX-JE work area above the engine block
        add hl,de
        ex de,hl
        pop hl
.nj:    or a
        sbc hl,de
        ld a,h
        inc a
        ld (k_hi),a
        ld a,(je_ok)
        or a
        jr z,.nk
        ld a,(k_pages)          ; work area = right above the kanji screen block
        ld b,a
        ld a,(k_hi)
        add a,b
        ld (je_work+1),a
        xor a
        ld (je_work),a
.nk:    ld (buf_end),hl
        ld (hl),LF
        ld de,bss_end
        ld (buf_start),de
        or a
        sbc hl,de
        jr c,.nomem
        ld a,h
        or a
        jr z,.nomem             ; less than 256 bytes for text
        call buf_clear
        ld a,0FFh
        ld (dirty_row),a
        ld de,recbuf
        ld c,F_SETDMA
        call bdos
        ld hl,CMDTAIL           ; argument: at most one file name
        ld e,(hl)
        ld d,0
        inc hl
        push hl
        add hl,de
        ld (hl),0
        pop hl
        call skip_sp
        ld a,(hl)
        or a
        jr z,.run
        ld de,fname
        call parse_name
        ld hl,msg_badname
        jr c,.fatal
        ld a,1
        ld (has_name),a
        call load_file
        ld hl,(msg_ptr)
        jr c,.fatal             ; do not start editing
.run:   call scr_init
        call set_full
        jp editor_loop
.nomem: ld hl,msg_oom
.fatal: call puts
        ld a,CR
        call putc
        ld a,LF
        call putc
        jp vi_exit

        INCLUDE "bios.asm"
        INCLUDE "vdp.asm"
        INCLUDE "kanji.asm"
        INCLUDE "kanji2.asm"
        INCLUDE "kfont.asm"
        INCLUDE "vfont.asm"
        ; MSXView font variables (vfont.asm): page 1 is the cartridge while the font is
        ; read, so they must lie below 4000h. Here in the image (69 bytes of zeros in
        ; VI.COM), not at the start of the workspace: the code now ends above 4000h
vf_vars: ds VF_VARS_SIZE
        ASSERT vf_vars+VF_VARS_SIZE <= 4000h
        ; the 16x16 glyph buffers and the direct-read cartridge's variables (kfont.asm):
        ; written / read with page 1 = the cartridge, so below 4000h too (in the image, zeros)
k_gly:  ds 8
k_kbuf: ds 32
k_dvars: ds K_DVARS_SIZE
        ASSERT k_dvars+K_DVARS_SIZE <= 4000h
        INCLUDE "je.asm"
        INCLUDE "dos.asm"
        INCLUDE "buffer.asm"
        INCLUDE "display.asm"
        INCLUDE "editor.asm"
        INCLUDE "command.asm"
        INCLUDE "search.asm"
        INCLUDE "subst.asm"
        INCLUDE "undo.asm"
        INCLUDE "dbcs.asm"
        INCLUDE "util.asm"
; the version (README, docs/INTERNALS.md 15): shown by ":ve"
ver_str: db "msx-kvi 0.9.3",0
code_end:
        OUTEND

        INCLUDE "vars.asm"

        DISPLAY "code+rodata: ",/D,code_end-0100h," bytes"
        DISPLAY "workspace:   ",/D,bss_end-bss_start," bytes"
        ASSERT code_end-0100h <= 19456  ; VI.COM target: 19KB (14KB + the 12-dot font cartridges and screens kh=8 / kh=12, the 12-dot glyphs made from the kanji ROM, the font of a direct-read cartridge)
