;==============================================================
; undo.asm - single-level undo ('u', a second 'u' redoes)
;
; Every change command replaces one contiguous region:
;   text[u_off .. u_off+u_new)  now holds the new text,
;   the u_old bytes it replaced are kept in the storage area
;   (VRAM after the text-mode tables: no main RAM is used).
; The buffer primitives report each change (u_ins/u_del/u_put).
; A change that is not contiguous, or whose old text does not fit
; in the storage, simply makes undo unavailable.
;==============================================================

; u_prep: start the change group of this command if needed.
;   NZ if the change must be recorded. Preserves BC, DE, HL.
u_prep:
        ld a,(u_busy)
        or a
        jr nz,.no
        ld a,(grp_on)
        or a
        jr nz,.on
        inc a
        ld (grp_on),a
        ld (u_valid),a
        ld (u_first),a
        push hl
        ld hl,0
        ld (u_old),hl
        ld (u_new),hl
        pop hl
.on:    ld a,(u_valid)
        or a
        ret
.no:    xor a
        ret

; u_ins: HL = offset, BC = count about to be inserted.
u_ins:  call u_prep
        ret z
        push hl
        push de
        ld a,(u_first)
        or a
        jr z,.cont
        xor a
        ld (u_first),a
        ld (u_off),hl
        ld (u_new),bc
        jr u_ret
.cont:  ex de,hl                ; DE = offset
        call u_inside           ; must be within [u_off, end]
        jr c,u_bad
        ld hl,(u_new)
        add hl,bc
        ld (u_new),hl
        jr u_ret

; u_del: HL = offset, BC = count about to be deleted (at gap_end).
u_del:  call u_prep
        ret z
        push hl
        push de
        ld a,(u_first)
        or a
        jr z,.cont
        xor a
        ld (u_first),a
        ld (u_off),hl
        ld h,a
        ld l,a
        ld (u_new),hl
        jr .save
.cont:  ex de,hl                ; DE = offset
        call u_inside           ; HL = end
        jr c,u_bad
        jr z,.save              ; right after the new text: old text
        push hl                 ; inside: deleting new text
        ex de,hl
        add hl,bc
        ex de,hl                ; DE = offset + count
        pop hl
        call cmp_hl_de
        jr c,u_bad
        ld hl,(u_new)
        or a
        sbc hl,bc
        ld (u_new),hl
        jr u_ret
.save:  ld hl,(gap_end)
        call u_append
u_ret:  pop de
        pop hl
        ret
u_bad:  xor a
        ld (u_valid),a
        jr u_ret

; u_put: HL = offset of a byte about to be overwritten.
u_put:  call u_prep
        ret z
        push hl
        push de
        push bc
        ex de,hl                ; DE = offset
        ld a,(u_first)
        or a
        jr z,.cont
        xor a
        ld (u_first),a
        ld (u_off),de
        ld hl,1
        ld (u_new),hl
        jr .save
.cont:  call u_inside
        jr c,.bad
        jr nz,.ret              ; overwriting new text
        ld hl,(u_new)           ; extends the region by one
        inc hl
        ld (u_new),hl
.save:  ex de,hl
        call ptr_of
        ld bc,1
        call u_append
        jr .ret
.bad:   xor a
        ld (u_valid),a
.ret:   pop bc
        pop de
        pop hl
        ret

; u_inside: DE = offset. HL = u_off + u_new (region end).
;   C if offset is outside [u_off, end]; Z if offset == end.
u_inside:
        ld hl,(u_off)
        call cmp_hl_de          ; u_off - offset
        jr z,.in
        ccf
        ret c                   ; offset < u_off
.in:    push bc
        ld bc,(u_new)
        add hl,bc
        pop bc
        jp cmp_hl_de            ; end - offset: C if offset > end

; u_append: HL = source, BC = count. Adds old text to the storage.
;   Preserves BC, DE.
u_append:
        push bc
        push de
        push hl
        ld hl,(u_old)
        add hl,bc
        jr c,.full
        ex de,hl                ; DE = new total
        ld hl,(ust_cap)
        call cmp_hl_de
        jr c,.full
        ld hl,(u_old)
        ld (u_old),de
        ld de,(ust_base)
        add hl,de               ; VRAM address
        pop de                  ; source
        call vram_put
        pop de
        pop bc
        ret
.full:  xor a
        ld (u_valid),a
        pop hl
        pop de
        pop bc
        ret

; k_u: undo the last change (a second u redoes it).
k_u:    ld a,(u_valid)
        or a
        ld hl,msg_noundo
        jp z,set_msg
        ld hl,(gap_end)         ; the old text must fit in memory
        ld de,(gap_start)
        or a
        sbc hl,de
        ld de,(u_old)
        call cmp_hl_de
        jp c,err_oom
        ld a,1
        ld (u_busy),a
        ld hl,(u_off)
        call ln_touch
        call move_gap
        ld hl,(ust_base)        ; old text back into the gap
        ld de,(gap_start)
        ld bc,(u_old)
        call vram_get
        ld hl,(gap_start)
        ld bc,(u_old)
        add hl,bc
        ld (gap_start),hl
        ld hl,(ust_cap)         ; new text (right after the gap) is
        ld de,(u_new)           ; kept for redo if it fits
        call cmp_hl_de
        jr nc,.keep
        xor a
        ld (u_valid),a
        jr .del
.keep:  ld hl,(ust_base)
        ld de,(gap_end)
        ld bc,(u_new)
        call vram_put
.del:   ld hl,(gap_end)
        ld bc,(u_new)
        add hl,bc
        ld (gap_end),hl
        ld hl,(u_old)
        ld de,(u_new)
        ld (u_new),hl
        ld (u_old),de
        xor a
        ld (u_busy),a
        call set_modified
        ld hl,(u_off)
        ld (cursor),hl
        jp set_full
