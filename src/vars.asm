;==============================================================
; vars.asm - fixed workspace (BSS). Not stored in VI.COM;
; cleared at startup. The text buffer starts at bss_end.
;==============================================================
bss_start:
buf_start:  ds 2
gap_start:  ds 2
gap_end:    ds 2
buf_end:    ds 2
yank_len:   ds 2
yank_chr:   ds 1            ; yank kind: 0 = lines, 1 = characters
cursor:     ds 2
want_col:   ds 2
top:        ds 2
leftcol:    ds 2
cur_ls:     ds 2
cur_col:    ds 2
lnum:       ds 2
ln_off:     ds 2            ; lines_upto: ln_num = the LFs in the text before the
ln_num:     ds 2            ;   offset ln_off
msg_ptr:    ds 2
msg_old:    ds 2
ins_start:  ds 2
tmp1:       ds 2
count:      ds 2            ; count typed before the command (0 = none)
rep_h:      ds 2
ins_rep:    ds 2
; undo
u_off:      ds 2
u_new:      ds 2
u_old:      ds 2
ust_base:   ds 2            ; VRAM storage for the old text
ust_cap:    ds 2
; '.' repeat
dot_count:  ds 2
rp_ptr:     ds 2
; file I/O
ld_rem:     ds 2
ld_wp:      ds 2
ld_n:       ds 2
ld_sp:      ds 2
ld_src:     ds 2
wr_ptr:     ds 2
wr_cnt:     ds 2
wr_cap:     ds 2
wr_buf:     ds 2
sv_name:    ds 2
; VDP
vnam:       ds 2
modified:   ds 1
keep_want:  ds 1
cur_row:    ds 1
dirty_row:  ds 1
redraw:     ds 1
mode:       ds 1
opt_nu:     ds 1
numw:       ds 1
visw:       ds 1
scr_w:      ds 1
vstride:    ds 1            ; name table row length (40/80)
scr_h:      ds 1
txt_rows:   ds 1
has_name:   ds 1
wq_flag:    ds 1
force_fl:   ds 1            ; :e! (discard changes)
srch_dir:   ds 1
sdir_tmp:   ds 1
pat_len:    ds 1
hist_n:     ds 1            ; entries stored
hist_w:     ds 1            ; next slot to write
hist_i:     ds 1            ; browsing position (0 = the typed line)
sub_all:    ds 1            ; :%s
sub_g:      ds 1
sub_plen:   ds 1
sub_rlen:   ds 1
sub_pat:    ds 2
sub_rep:    ds 2
sub_cur:    ds 2
sub_end:    ds 2
sub_n:      ds 2
sub_need:   ds 2
sub_dlt:    ds 2
sub_first:  ds 2
sub_last:   ds 2
ins_tmp:    ds 1
ins_open:   ds 1
sess_start: ds 1
tmp2:       ds 1
r_trail:    ds 1            ; r: trail byte of a 2-byte replacement
rp_trail:   ds 1            ; REPLACE: next typed byte is a trail byte
bt_lead:    ds 1            ; build_text: last skipped byte was a lead
fd_started: ds 1
cmd_prompt: ds 1
bot_src:    ds 1            ; 1 while a prompt is open: the bottom row is the
                            ;   command line and the cursor sits on it.
                            ;   Written by read_cmdline only
cmd_len:    ds 1            ; bytes in cmdbuf; valid while bot_src = 1, set by draw_cmd
u_valid:    ds 1
u_first:    ds 1
u_busy:     ds 1
grp_on:     ds 1
dot_valid:  ds 1
dot_len:    ds 1
rec_on:     ds 1
rec_len:    ds 1
rec_ovf:    ds 1
rp_on:      ds 1
rp_len:     ds 1
is_msx2:    ds 1
is_kanji:   ds 1
k_ok:       ds 1            ; kanji ROM present
k_jis2:     ds 1            ; JIS level 2 present
k_cart:     ds 1            ; 0: kanji ROM ports; else direct-read cartridge slot | 40h (kfont.asm)
k_cptr:     ds 2            ; next byte of the cartridge glyph (k_inir)
k_hi:       ds 1            ; high byte of the engine RAM block (kanji.asm)
k_pages:    ds 1            ; pages of that block (ENG_PAGES / G2_PAGES)
k_top:      ds 1            ; ring slot of screen row 0
k_fontok:   ds 1            ; BIOS font copied to VRAM
k_cur_on:   ds 1            ; cursor block drawn
k_cur_row:  ds 1
k_col:      ds 1
k_rrow:     ds 1
k_fp:       ds 2
k_m80:      ds 1            ; 80 column kanji screen (6 dot cells)
k_cw:       ds 1            ; cell width in dots
k_g2:       ds 1            ; the kanji screen is GRAPHIC2 (kanji2.asm), not SCREEN 6
k_nar:      ds 1            ; GRAPHIC2 with a 2-byte character in one cell (kanji=2)
                            ; (k_w12, the 12-dot screen's height, is in vf_vars: vfont.asm)
k_num:      ds 1            ; the kanji screen, 1 .. 8 (:set kanji=N; the table is at k_setn, kanji.asm): the one
                            ;   shown, on the text screen the one :set kanji goes to
k_rh:       ds 1            ; SCREEN 6: scanlines in a text row: 16 (the kanji ROM), 12 / 8 (the 12-dot screens)
k_tm:       ds 1            ; SCREEN 6: the mask of k_top: 15 (rows of 16 scanlines), 63 (12 / 8: 64 rows = 768 / 512)
bn_dst:     ds 2            ; build_nar: the first text cell in rowbuf
k_cur_col:  ds 1            ; GRAPHIC2 cursor block: first cell, cells
k_cur_w:    ds 1
; kanji screen backend: a JP per entry, copied from K6VEC / G2VEC (k_setvec).
;   Only called while is_kanji.
k_vec:
kv_row:     ds 3            ; C = screen row: rowbuf -> screen
kv_csr:     ds 3            ; H = column, L = row (1-based): cursor block
kv_coff:    ds 3            ; remove the cursor block
kv_up:      ds 3            ; HL = new top, one line down
kv_down:    ds 3            ; HL = new top, one line up
kv_xor:     ds 3            ; A = screen row, C = first cell, B = cells: invert
kv_off:     ds 3            ; leave the kanji screen (registers); caller re-inits text
kv_ank:     ds 3            ; A = character at k_col -> row image
kv_kanji:   ds 3            ; B = lead, C = trail at k_col -> row image
kv_knar:    ds 3            ; B = lead, C = trail at k_col: one cell (kanji8)
k_vec_end:
k_cnt:      ds 1
k_v:        ds 4
k_sp:       ds 2
sv_rg7:     ds 1
sv_rg8:     ds 1
sv_rg9:     ds 1
; k_gly, k_kbuf: in main.asm, below 4000h (a direct-read cartridge's font is read into them
;   with page 1 = the cartridge, kfont.asm)
hn_boot:    ds 1            ; HAL NOTE: the kanji ROM levels it had on at the start (kanji.asm)
sy_a:       ds 1            ; vf_synth: the first source scanline of the next one made
sy_m:       ds 1            ; and its mask (3: kh=12, 1: kh=8), right after sy_a
sy_op:      ds 2            ; vf_synth: where the next bytes go in vf_buf
g12_al:     ds 81           ; the 12-dot screen: the ASCII cells of a row, (cell + 1, code), 0 (kanji2.asm)
k_cmd:      ds 11
k_cmd2:     ds 11
je_ok:      ds 1            ; MSX-JE found (je.asm)
je_slot:    ds 1
je_entry:   ds 2
je_size:    ds 2
je_ram:     ds 2            ; first RAM address the FEP uses (0: it claims none)
je_vpage:   ds 2            ; first VRAM page (256 bytes) it uses (0: none)
je_work:    ds 2
je_on:      ds 1
je_keep:    ds 1            ; je_on of the body while a prompt is open
je_fsv:     ds 1            ; je_fbuf holds the saved function key strings
je_fbuf:    ds 160          ; FNKSTR while JE is on (je_fsave / je_frest)
je_busy:    ds 1
je_inv:     ds 1
je_idle:    ds 1
je_st:      ds 1
je_wcx:     ds 1
je_wcur:    ds 1
je_x0v:     ds 1
k_ul:       ds 1            ; kv_xor: 1 = set the bottom line of the cells instead (MSX-JE underline)
je_wl:      ds 1
je_rp:      ds 2
je_stp:     ds 2
je_wtxt:    ds JE_WIN
je_wrev:    ds JE_WIN
je_at:      ds JE_WIN+1
vdp_rd:     ds 1
vdp_wr:     ds 1
vflag:      ds 1
vdir:       ds 1
sv_linl40:  ds 1
sv_scrmod:  ds 1
sv_cnsdfg:  ds 1
sv_csrsw:   ds 1
fname:      ds 12
argname:    ds 12
bakname:    ds 12
tmpname:    ds 12
fcb:        ds FCB_SIZE
recbuf:     ds 128
cmdbuf:     ds 82
patbuf:     ds 82
hstash:     ds HIST_SZ      ; line being typed while browsing the history
hist_buf:   ds HIST_N*HIST_SZ
stbuf:      ds 82
numbuf:     ds 8
rowbuf:     ds 80
rowtr:      ds 32           ; kanji8: trail byte of a 2-byte character in that cell (0: none)
cur_rec:    ds REC_MAX
dot_buf:    ds REC_MAX
bss_end:
