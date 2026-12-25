;==============================================================
; display.asm - screen update (only module that knows the layout)
;   Text rows are built in rowbuf and written straight into the VDP
;   name table (vdp.asm); the BIOS is used only for CHGET/cursor.
;   One text line per screen row (no wrap, horizontal scroll by
;   leftcol); bottom row = status / command line.
;==============================================================

set_full:
        ld a,RD_FULL
        jr set_rd
mark_line:
        ld a,RD_LINE
        jr set_rd
mark_below:
        ld a,(cur_row)
        ld hl,dirty_row
        cp (hl)
        jr nc,.k
        ld (hl),a
.k:     ld a,RD_BELOW
        jr set_rd
; mark_lines: the lines from offset HL (a line start) on are about to change:
;   redraw from the cursor row, or everything if they start above it (cur_ls
;   and cur_row are still those of the last display_update). If they start
;   above the top line it moves there: it must stay a line start, and text put
;   in before the next display_update ('.') would leave it inside one.
;   Preserves BC, HL.
mark_lines:
        push hl
        ld de,(top)
        call cmp_hl_de
        jr nc,.v
        ld (top),hl
        call scroll_msg
.v:
        ld de,(cur_ls)
        call cmp_hl_de
        push af
        call c,set_full
        pop af
        call nc,mark_below
        pop hl
        ret
; set_msg: HL = message (0 = none). Returns NC.
set_msg_stbuf:
        ld hl,stbuf
set_msg:
        ld (msg_ptr),hl
        ld hl,0                 ; a new message: not the one shown before the key
        ld (msg_old),hl
mark_stat:
        ld a,RD_STAT
set_rd: ld hl,redraw
        or (hl)
        ld (hl),a
        ret

clear_msg:
        ld hl,0
        jr set_msg

; scroll_msg: the top line changed; a message that was already showing
; before this key (msg_old) is stale, drop it. Keeps all registers.
scroll_msg:
        push af
        push bc
        push de
        push hl
        ld hl,(msg_ptr)
        ld a,h
        or l
        jr z,.x
        ld de,(msg_old)
        sbc hl,de               ; NC from the OR above
        call z,clear_msg
.x:     pop hl
        pop de
        pop bc
        pop af
        ret

; display_update: make the cursor visible, redraw what changed,
; place the hardware cursor.
display_update:
        ld a,(is_kanji)
        or a
        call nz,kv_coff      ; the block would scroll with its row
        ld hl,(cursor)
        call line_start
        ld (cur_ls),hl
        ex de,hl                ; DE = cursor line start
        ld hl,(top)
        call cmp_hl_de
        jr c,.count
        ld a,0
        jp z,.setrow
        ld a,(is_kanji)         ; cursor above screen
        or a
        jr z,.upf
        ld a,(redraw)
        and RD_FULL+RD_LINE+RD_BELOW
        jr nz,.upf
        push hl                 ; old top
        push de                 ; new top
        ex de,hl
        call next_line
        pop de
        ex (sp),hl              ; HL = old top
        pop bc                  ; BC = line after the new top
        or a
        sbc hl,bc
        jr nz,.upf
        ld (top),de             ; one line up: kanji ring scroll
        call scroll_msg
        ex de,hl
        call kv_down
        xor a
        jr .setrow
.upf:   ld (top),de
        call scroll_msg
        call set_full
        xor a
        jr .setrow
.count: ld b,0                  ; rows from top to cursor line
        ld a,(txt_rows)
        ld c,a
.cl:    call next_line
        inc b
        ld a,b
        cp c
        jr z,.scroll
        call cmp_hl_de
        jr c,.cl
        ld a,b
        jr .setrow
.scroll: ex de,hl               ; cursor line becomes the last row
        ld b,0
        dec c
.sl:    ld a,h
        or l
        jr z,.sdone
        ld a,b
        cp c
        jr z,.sdone
        dec hl
        call line_start
        inc b
        jr .sl
.sdone: ld a,(is_kanji)
        or a
        jr z,.sf
        ld a,(redraw)
        and RD_FULL+RD_LINE+RD_BELOW
        jr nz,.sf
        push hl                 ; new top
        push bc
        ld hl,(top)
        call next_line
        pop bc
        pop de
        call cmp_hl_de
        ex de,hl                ; HL = new top
        jr nz,.sf
        ld (top),hl             ; one line down: kanji ring scroll
        call scroll_msg
        push bc
        call kv_up
        pop bc
        ld a,b
        jr .setrow
.sf:    ld (top),hl
        call scroll_msg
        call set_full
        ld a,b
.setrow: ld (cur_row),a
        ; --- horizontal ---
        ld hl,(cursor)
        call col_of
        ld (cur_col),hl
        call vis_width          ; C = visible text columns
        ld de,(leftcol)
        or a
        sbc hl,de               ; col - leftcol
        jr c,.hadj
        ld a,h
        or a
        jr nz,.hadj
        ld a,l
        cp c
        jr c,.hok
.hadj:  ld hl,(cur_col)
        ld b,0
        srl c
        or a
        sbc hl,bc
        jr nc,.hset
        ld hl,0
.hset:  ld (leftcol),hl
        call set_full
.hok:   ; --- redraw ---
        ld a,(redraw)
        bit 0,a                 ; RD_FULL
        jr z,.nofull
        ld hl,(top)
        ld b,0
        call draw_rows
        call draw_bottom
        jr .done
.nofull: bit 2,a                ; RD_BELOW
        jr nz,.below
        bit 1,a                 ; RD_LINE
        call nz,draw_cline
        jr .stat
.below: ld a,(dirty_row)
        ld b,a
        ld c,0
        ld hl,(top)
.bw:    ld a,c
        cp b
        jr z,.bdraw
        call adv_row
        inc c
        jr .bw
.bdraw: call draw_rows
.stat:  ld a,(redraw)
        and RD_STAT
        call nz,draw_bottom
.done:  xor a
        ld (redraw),a
        dec a
        ld (dirty_row),a
        jp place_csr

; The cursor is in the text, or on the bottom row while a prompt is open
; (bot_src). csr_row, csr_x, place_csr and draw_cur are the only places
; that tell the two apart, so whatever follows the cursor (the MSX-JE
; window in je.asm) works in a prompt as it does in the text.

; csr_row: A = screen row of the cursor (0 = top). Preserves BC, DE, HL.
csr_row:
        ld a,(bot_src)
        or a
        ld a,(cur_row)
        ret z
        ld a,(scr_h)
        dec a
        ret

; csr_x: A = screen column of the cursor (0 = left edge of the screen).
;   Destroys DE, HL.
csr_x:  ld a,(bot_src)
        or a
        jr z,.text
        ld a,(cmd_len)          ; after the prompt character and the text
        inc a                   ;   (bytes = cells: a Shift_JIS kanji is
        ret                     ;   two of each)
.text:  ld hl,(cur_col)
        ld de,(leftcol)
        or a
        sbc hl,de
        ld a,(numw)
        add a,l
        ret

; place_csr: put the hardware cursor there (CHGET shows it).
;   Destroys A, DE, HL.
place_csr:
        call csr_x
        inc a
        ld h,a
        call csr_row
        inc a
        ld l,a
        jp set_csr

; draw_cur: redraw the row the cursor is on. On the kanji screen that
;   takes the cursor block off it; place_csr puts it back.
draw_cur:
        ld a,(bot_src)
        or a
        jp nz,draw_bottom
; draw_cline: redraw the text line the cursor is on.
draw_cline:
        ld hl,(cur_ls)
        ld a,(cur_row)
        ld b,a
        call calc_lnum
        jp draw_row

; vis_width: C = number of text columns (screen width - numw).
vis_width:
        ld a,(numw)
        ld c,a
        ld a,(scr_w)
        sub c
        ld c,a
        ld (visw),a
        ret

; adv_row: HL = row start offset -> next row start (stays past EOF).
adv_row:
        push de
        call cmp_len
        pop de
        jp c,next_line
        ld a,h
        or l
        ret nz
        jp next_line            ; empty buffer: virtual first line

; calc_lnum: lnum = line number of offset HL (if :set nu). Preserves HL, BC.
calc_lnum:
        ld a,(opt_nu)
        or a
        ret z
        push hl
        call lines_upto
        inc hl
        ld (lnum),hl
        pop hl
        ret

; draw_rows: B = first row, HL = its offset. Draws to the last text row.
draw_rows:
        call calc_lnum
.lp:    ld a,(txt_rows)
        cp b
        ret z
        push bc
        call draw_row
        pop bc
        inc b
        jr .lp


; draw_row: B = row (0-based), HL = offset -> HL = next row offset.
;   The row is built in rowbuf and written to VRAM in one go.
draw_row:
        push bc
        call clr_row
        call cmp_len
        jr c,.text
        ld a,h
        or l
        jr z,.text              ; empty buffer shows one empty line
        ld a,'~'
        ld (rowbuf),a
        jr .out
.text:  ld de,rowbuf
        ld a,(opt_nu)
        or a
        call nz,put_lnum
        call build_text
.out:   pop bc
        call je_ovl             ; MSX-JE window, if it is on this row
        push hl
        ld a,b
        call row_flush
        pop hl
        ret

; clr_row: rowbuf = spaces. Preserves BC, HL.
clr_row:
        push hl
        push bc
        di                      ; 80 spaces: the stack as a fill (as k_clr does)
        ld (k_sp),sp
        ld sp,rowbuf+80
        ld hl,2020h
        ld b,10
.f:     push hl
        push hl
        push hl
        push hl
        djnz .f
        ld sp,(k_sp)
        ei
        ld a,(k_nar)            ; kanji8: clear the trail bytes (rowtr)
        or a
        jr z,.x
        ld hl,rowtr
        ld de,rowtr+1
        ld bc,31
        ld (hl),0
        ldir
.x:     pop bc
        pop hl
        ret

; row_flush: A = screen row (0-based). rowbuf -> name table.
row_flush:
        ld c,a
        ld a,(is_kanji)
        or a
        jp nz,kv_row
        ld a,c
        ld hl,(vnam)
        or a
        jr z,.go
        ld b,a
        ld a,(vstride)
        ld e,a
        ld d,0
.l:     add hl,de
        djnz .l
.go:    ld de,rowbuf
        ld a,(scr_w)
        ld c,a
        ld b,0
        jp vram_put

; build_text: HL = line start offset, DE = destination in rowbuf.
;   Copies the visible part (leftcol, TAB expansion, visw cells).
;   The byte is the character code (DISPLAY_CHAR: 1 byte = 1 cell).
;   Returns HL = next line offset.
build_text:
        ld a,(k_nar)
        or a
        jp nz,build_nar
        push hl
        call ptr_of
        ld ix,gap_start
        push de
        ld de,(leftcol)         ; DE = columns to skip
        ld bc,0                 ; B = spaces left of a split TAB, C = col
        xor a
        ld (bt_lead),a
.skip:  ld a,d
        or e
        jr z,.p2
        ld a,(hl)
        cp LF
        jr z,.p2
        call .lead
        call .adv
        cp TAB
        jr z,.stab
        inc c
        dec de
        jr .skip
.stab:  ld a,c                  ; CHAR_WIDTH of TAB
        or 7
        inc a
        ld b,a
        sub c                   ; A = width
        ld c,b
        ld b,0
        inc d
        dec d
        jr nz,.sub
        cp e
        jr c,.sub
        jr z,.sub
        sub e                   ; TAB crosses the left edge
        ld b,a
        ld de,0
        jr .p2
.sub:   push bc
        ld b,a
        ld a,e
        sub b
        ld e,a
        jr nc,.nb
        dec d
.nb:    pop bc
        jr .skip
.p2:    pop de
        ld a,b
        ex af,af'
        ld a,(visw)
        ld b,a                  ; B = cells left
        ex af,af'
.pend:  or a
        jr z,.tl
        inc de                  ; rowbuf is already spaces
        dec b
        jr z,.done
        dec a
        jr .pend
.tl:    ld a,(bt_lead)          ; skip the orphan trail byte (shown as
        or a                    ; a space: rowbuf is already spaces)
        jr z,.lp
        ld a,(hl)
        cp LF
        jr z,.done
        call .adv
        inc de
        inc c
        dec b
        jr z,.done
.lp:    ld a,(hl)
        cp LF
        jr z,.done
        call .adv
        cp TAB
        jr z,.tab
        ld (de),a
        inc de
        inc c
        djnz .lp
        jr .done
.tab:   inc de
        inc c
        dec b
        jr z,.done
        ld a,c
        and 7
        jr nz,.tab
        jr .lp
.done:  pop hl
        jp next_line
; .lead: A = skipped byte. bt_lead = it is a lead byte (kanji mode)
;   that is not itself the trail of the previous one. Preserves A.
.lead:  push af
        ld a,(is_kanji)
        or a
        jr z,.l0
        ld a,(bt_lead)
        or a
        jr nz,.l0               ; this byte is a trail byte
        pop af
        push af
        call is_lead
        sbc a,a
        jr .l1
.l0:    xor a
.l1:    ld (bt_lead),a
        pop af
        ret
; next byte address, skipping the gap. Preserves A.
.adv:   inc hl
        push af
        ld a,l
        cp (ix+0)
        jr nz,.a1
        ld a,h
        cp (ix+1)
        jr nz,.a1
        ld hl,(gap_end)
.a1:    pop af
        ret

; nar_step: HL = offset of a character, BC = its column (kanji8) -> BC = the
;   column after it, HL = the next character, D = its first byte, E = its
;   trail byte (0: a 1-byte character). Z (nothing done) on LF.
nar_step:
        call char_at
        cp LF
        ret z
        ld d,a
        ld e,0
        inc hl
        cp TAB
        jr nz,.nt
        ld a,c
        or 7
        ld c,a
        inc bc
        or 1
        ret
.nt:    inc bc
        call is_lead
        jr nc,.x
        call char_at
        call is_trail
        jr nc,.x
        ld e,a
        inc hl
.x:     or 1
        ret

; build_nar: build_text on the kanji8 screen (k_nar): every character but
;   TAB is one cell; a Shift_JIS pair puts its lead byte in rowbuf and its
;   trail byte in rowtr (k_cells draws it in one cell); a lead byte without
;   its trail is a blank cell. HL = line start offset, DE = first cell in
;   rowbuf -> HL = next line offset.
build_nar:
        push hl
        ld (bn_dst),de
        ld bc,0                 ; column of the next character
.lp:    call nar_step           ; BC = the column after it, D / E = its bytes
        jr z,.done              ; LF
        ld a,d
        cp TAB
        jr z,.lp                ; its cells stay spaces
        ld a,e
        or a
        jr nz,.w
        ld a,d
        call is_lead
        jr nc,.w
        ld d,' '                ; a lead byte on its own
.w:     push hl
        ld h,b
        ld l,c
        dec hl                  ; its column
        push de
        ld de,(leftcol)
        or a
        sbc hl,de               ; its cell in the visible part
        pop de
        jr c,.nx                ; left of it
        ld a,h
        or a
        jr nz,.end
        ld a,(visw)
        dec a
        cp l
        jr c,.end               ; right of it: the row is full
        push de
        ld de,(bn_dst)
        add hl,de
        pop de
        ld (hl),d
        push bc
        ld bc,rowtr-rowbuf
        add hl,bc
        ld (hl),e
        pop bc
.nx:    pop hl
        jr .lp
.end:   pop hl
.done:  pop hl
        jp next_line

; adv_col (CHAR_WIDTH): A = byte, BC = column -> BC = next column.
adv_col:
        cp TAB
        jr z,.tab
        inc bc
        ret
.tab:   ld a,c
        or 7
        ld c,a
        inc bc
        ret

; put_lnum: DE = rowbuf position. Line number right aligned in
;   NUMW-1 cells + space; DE advanced by NUMW. Preserves HL.
put_lnum:
        push hl
        push de
        ld hl,(lnum)
        push hl
        inc hl
        ld (lnum),hl
        pop hl
        ld de,numbuf
        call fmt_dec
        ex de,hl
        ld de,numbuf
        or a
        sbc hl,de
        ld c,l                  ; digits
        ld b,0
        pop de
        ld a,NUMW-1
        sub c
        add a,e
        ld e,a
        jr nc,.n
        inc d
.n:     ld hl,numbuf
        ldir
        inc de
        pop hl
        ret

; cmd_max: A = the longest command text the bottom row shows: the prompt
;   character and the cursor take a cell each, and "JE" its three columns
;   wherever MSX-JE can be turned on. They are kept free whether it shows
;   or not: turning it on does not shorten what is already typed, so text
;   let in under it would be drawn over. Preserves BC, DE, HL.
cmd_max:
        push hl
        ld hl,is_kanji
        ld a,(je_ok)
        and (hl)                ; both are 0 or 1
        pop hl
        ld a,(scr_w)            ; (LD keeps the flags)
        jr z,.n
        sub 3
.n:     sub 2
        ret

; draw_cmd: B = command length. The command line, and the cursor after it.
draw_cmd:
        ld a,b
        ld (cmd_len),a
        call draw_bottom
        jp place_csr

; draw_bottom: redraw the bottom row. With no prompt open (bot_src = 0) it
;   is the status line: msg_ptr, or the mode indicator. With one open it
;   is the command line: cmd_prompt and cmd_len bytes of cmdbuf. It draws
;   the row only; the cursor is place_csr's. Destroys A, BC, DE, HL.
draw_bottom:
        call clr_row
        ld a,(bot_src)
        or a
        jr nz,.cmd
        ld hl,(msg_ptr)
        ld a,h
        or l
        jr nz,.have
        ld a,(mode)
        ld hl,str_ins
        dec a
        jr z,.have
        ld hl,str_rep
        dec a
        jr z,.have
        ld hl,str_none
.have:  ld de,rowbuf
        ld a,(scr_w)
        ld b,a
.lp:    ld a,(hl)
        or a
        jr z,.je
        ld (de),a
        inc hl
        inc de
        djnz .lp
        jr .je
.cmd:   ld a,(cmd_len)
        ld b,a
        ld de,rowbuf
        ld a,(cmd_prompt)
        ld (de),a
        inc de
        ld a,b
        or a
        jr z,.je
        ld c,b
        ld b,0
        ld hl,cmdbuf
        ldir
.je:    ld a,(je_on)            ; MSX-JE on: "JE" at the right end
        or a
        jr z,.out
        ld a,(scr_w)
        sub 3
        ld e,a
        ld d,0
        ld hl,rowbuf
        add hl,de
        ld (hl),'J'
        inc hl
        ld (hl),'E'
.out:   ld a,(scr_h)
        dec a
        ld b,a
        call je_ovl             ; MSX-JE window, if it is on this row. It
        ld a,b                  ;   goes on after the JE indicator and may
        jp row_flush            ;   cover it; je_ovl keeps BC
