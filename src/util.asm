;==============================================================
; util.asm - number formatting, messages
;==============================================================

; fmt_dec: HL = value -> decimal digits at DE (no terminator).
fmt_dec:
        xor a
        ld (fd_started),a
        ld bc,-10000
        call .dig
        ld bc,-1000
        call .dig
        ld bc,-100
        call .dig
        ld bc,-10
        call .dig
        ld a,l
        add a,'0'
        ld (de),a
        inc de
        ret
.dig:   ld a,'0'-1
.lp:    inc a
        add hl,bc
        jr c,.lp
        sbc hl,bc
        cp '0'
        jr nz,.put
        ld a,(fd_started)
        or a
        ret z
        ld a,'0'
.put:   ld (de),a
        inc de
        ld a,1
        ld (fd_started),a
        ret

err_oom:
        ld hl,msg_oom
        call set_msg
        scf
        ret

;--------------------------------------------------------------
; read-only data
;--------------------------------------------------------------
str_ins:      db "-- INSERT --",0
str_rep:      db "-- REPLACE --",0
str_noname:   db "[No Name]",0
str_q:        db "\" ",0
str_l:        db "L, ",0
str_c:        db "C",0
str_mod:      db " [Modified]",0
str_new:      db " [New File]",0
str_gmod:     db "  +",0
str_gline:    db "  Line ",0
str_gcol:     db "  Col ",0
str_written:  db " written",0
str_et:       db "et ",0
str_mber:     db "mber",0
str_lumns:    db "lumns",0
str_kanji:    db "kanji",0
str_rsion:    db "rsion",0
str_co:       db "co=",0
str_brk:      db "()[]{}"             ; %: opening, closing
msg_nokanji:  db "No kanji ROM",0
msg_msx1:     db "Not on MSX1",0
msg_nofont:   db "No 12-dot font",0
msg_usek:     db "Use kanji=1-8",0
msg_toolarge: db "E: FILE TOO LARGE",0
msg_read:     db "E: READ ERROR",0
msg_write:    db "E: WRITE ERROR",0
msg_create:   db "E: CREATE ERROR",0
msg_rename:   db "E: RENAME ERROR",0
msg_nofile:   db "E: NO FILE",0
msg_oom:      db "E: OUT OF MEMORY",0
msg_badcmd:   db "E: INVALID COMMAND",0
msg_badname:  db "E: BAD FILE NAME",0
msg_nowrite:  db "E: NO WRITE SINCE LAST CHANGE",0
msg_notfound: db "E: PATTERN NOT FOUND",0
msg_nopat:    db "E: NO PREVIOUS PATTERN",0
msg_noundo:   db "E: CANNOT UNDO",0
tmpname_rom:  db 0,"VITEMP  $$$"
str_none      equ tmpname_rom   ; empty string (first byte is 0)
