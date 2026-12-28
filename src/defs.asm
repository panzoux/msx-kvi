;==============================================================
; defs.asm - constants
;==============================================================

; --- MSX BIOS entries (main ROM, called through CALSLT) ---
RDSLT   equ 000Ch       ; also present in DOS page 0
CALSLT  equ 001Ch       ; also present in DOS page 0
MSXVER  equ 002Dh       ; ROM byte: 0=MSX1, 1=MSX2, ...
WRTVDP  equ 0047h
CHGMOD  equ 005Fh
INITXT  equ 006Ch
INIT32  equ 006Fh
CHGET   equ 009Fh
CHPUT   equ 00A2h
POSIT   equ 00C6h
ERAFNK  equ 00CCh
DSPFNK  equ 00CFh

; --- MSX system variables ---
LINL40  equ 0F3AEh
LINLEN  equ 0F3B0h
CRTCNT  equ 0F3B1h
CNSDFG  equ 0F3DEh
RG0SAV  equ 0F3DFh      ; VDP R#0 mirror
RG1SAV  equ 0F3E0h      ; VDP R#1 mirror
RG7SAV  equ 0F3E6h
RG8SAV  equ 0FFE7h
RG9SAV  equ 0FFE8h
CSRY    equ 0F3DCh
CSRX    equ 0F3DDh
NAMBAS  equ 0F922h      ; current name table base (set by INITXT)
CGPBAS  equ 0F924h      ; current pattern generator base
VDP_RD  equ 0006h       ; main ROM byte: VDP read port
VDP_WR  equ 0007h       ; main ROM byte: VDP write port
INTFLG  equ 0FC9Bh
CSRSW   equ 0FCA9h
SCRMOD  equ 0FCAFh
EXTBIO  equ 0FFCAh      ; extended BIOS hook (D = device)
EXPTBL  equ 0FCC1h

; --- MSX-DOS1 ---
BDOS    equ 0005h
TPATOP  equ 0006h
CMDTAIL equ 0080h

F_OPEN   equ 0Fh
F_CLOSE  equ 10h
F_DELETE equ 13h
F_READ   equ 14h
F_WRITE  equ 15h
F_CREATE equ 16h
F_RENAME equ 17h
F_SETDMA equ 1Ah
F_WRBLK  equ 26h        ; random block write
F_RDBLK  equ 27h        ; random block read

FCB_SIZE equ 37
FCB_RECSZ equ 14        ; record size (2 bytes)
FCB_SIZE_LO equ 16      ; file size (4 bytes)
FCB_CR   equ 32         ; current record
FCB_RR   equ 33         ; random record (4 bytes)
FCB_NEW  equ 17         ; rename: new name (11 bytes)

; --- characters / keys ---
K_CTRLB equ 02h
K_CTRLC equ 03h
K_CTRLD equ 04h
K_CTRLN equ 0Eh
K_CTRLP equ 10h
K_CTRLF equ 06h
K_CTRLG equ 07h
K_CTRLL equ 0Ch
BS      equ 08h
TAB     equ 09h
LF      equ 0Ah
CR      equ 0Dh
K_CTRLU equ 15h
K_RIGHT equ 1Ch          ; MSX cursor keys (CHGET): 1Ch-1Fh
K_LEFT  equ 1Dh
K_UP    equ 1Eh
K_DOWN  equ 1Fh
EOFCH   equ 1Ah
ESC     equ 1Bh

; --- memory ---
STACK_SIZE equ 768
GUARD      equ 16

; --- editor modes ---
M_NORMAL  equ 0
M_INSERT  equ 1
M_REPLACE equ 2

; --- redraw flags ---
RD_FULL  equ 01h
RD_LINE  equ 02h
RD_BELOW equ 04h
RD_STAT  equ 08h

NUMW    equ 6           ; width of line number column (":set nu")
HIST_N  equ 8           ; ex command history entries (power of 2)
HIST_SZ equ 82          ; bytes per entry (= cmdbuf)
REC_MAX equ 64          ; key record for '.' (spec 13: fixed ~64 bytes)
