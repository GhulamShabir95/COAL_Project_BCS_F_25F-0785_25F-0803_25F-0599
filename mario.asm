; ======================================================================
;  SUPER MARIO ENGINE  -  EL2003 COAL Semester Project (BCS Fall 25)
;  Project Group  Section: BCS-3F
;  Team Members:
;     * Ghulam Shabir (25F-0785) - Modules 1-5
;     * M. Kaleem     (25F-0599) - Modules 6-10
;     * Ahmad Mujtaba  (25F-0803) - Modules 11-15
;  16-bit x86 real mode | NASM .COM | VGA mode 13h | DOSBox
;
;  Build :  nasm -f bin src\mario.asm -o MARIO.COM   (see build.bat)
;  Run   :  DOSBox  ->  MARIO.COM      (set  cycles=max  in DOSBox)
;
;  Calling convention used everywhere:
;     * arguments are pushed on the stack, left to right
;     * the procedure removes them itself with  RET n
;     * a procedure preserves every register it does not return
;       (results come back in AX)
; ======================================================================
        bits    16
        org     100h

        jmp     main

; ----------------------------------------------------------------------
;  Named constants
; ----------------------------------------------------------------------
SCREEN_W        equ 320
SCREEN_H        equ 200
TILE            equ 16
MAP_COLS        equ 60
MAP_ROWS        equ 12
MAP_SIZE        equ 720                 ; 60 * 12
LEVEL_PIX       equ 960                 ; level width in pixels
MAX_CAM         equ 640                 ; level width - screen width
FB_PARAS        equ 4000                ; 64000 bytes / 16 = paragraphs
SKY_WORD        equ 2121h               ; two sky pixels (colour 33)
PAL_COUNT       equ 17                  ; characters used in the sprite art
TILE_CHAR_COUNT equ 13

; tile codes (Appendix A.2)
TILE_SKY        equ 0
TILE_GROUND     equ 1
TILE_BRICK      equ 2
TILE_QCOIN      equ 3
TILE_QMUSH      equ 4
TILE_EMPTY      equ 5
TILE_COIN       equ 11
TILE_FLAG       equ 12

; sprite drawing flags
FLAG_MIRROR     equ 1
FLAG_HALF       equ 2

; scan codes (Appendix A.3)
KEY_ESC         equ 01h
KEY_P           equ 19h
KEY_ENTER       equ 1Ch
KEY_LSHIFT      equ 2Ah
KEY_SPACE       equ 39h
KEY_LEFT        equ 4Bh
KEY_RIGHT       equ 4Dh
KEY_UP          equ 48h
KEY_DOWN        equ 50h
KEY_F1          equ 3Bh                 ; debug: time = 5
KEY_F2          equ 3Ch                 ; debug: coins = 99
KEY_F3          equ 3Dh                 ; debug: become Super Mario

; game states (Section 5.12)
ST_TITLE        equ 0
ST_PLAY         equ 1
ST_PAUSE        equ 2
ST_DYING        equ 3
ST_LIFELOST     equ 4
ST_WIN          equ 5
ST_COMPLETE     equ 6
ST_GAMEOVER     equ 7
ST_EXIT         equ 8

; physics (8.8 fixed point, Appendix A.5)
ACCEL           equ 0020h
BRAKE           equ 0040h
FRICTION        equ 0010h
WALK_MAX        equ 0180h
RUN_MAX         equ 0280h
GRAVITY         equ 0040h
JUMP_START      equ 0FA80h              ; -5.5
JUMP_CUT        equ 0FE00h              ; -2.0
MAX_FALL        equ 0400h
STOMP_BOUNCE    equ 0FD00h              ; -3.0
STOMP_BOUNCE_HI equ 0FC00h              ; -4.0 when Space is held
DEATH_HOP       equ 0FB20h              ; about 48 pixels of hop
GOOMBA_SPEED    equ 0080h
KOOPA_SPEED     equ 00C0h
SHELL_SPEED     equ 0300h
MUSH_SPEED      equ 0100h

; timing (frames; the game runs at about 27 frames per second)
INVULN_FRAMES   equ 54                  ; 2 seconds
FLAT_FRAMES     equ 27                  ; flat Goomba, 1 second
DEATH_FRAMES    equ 40                  ; 1.5 seconds
LIFELOST_FRAMES equ 54                  ; 2 seconds
WIN_WALK_FRAMES equ 27                  ; 1 second
KICK_GRACE      equ 8
FLAG_BASE_Y     equ 144                 ; feet position on the pole base block

; enemy record layout (16 bytes per record)
E_TYPE          equ 0
E_STATE         equ 1
E_X             equ 2
E_Y             equ 4                   ; y of the FEET (first pixel below)
E_ACC           equ 6                   ; fraction accumulator for slow speeds
E_DIR           equ 7                   ; +1 right, -1 (0FFh) left
E_TIMER         equ 8
E_GRACE         equ 9
E_SIZE          equ 16
MAX_ENT         equ 12

T_NONE          equ 0
T_GOOMBA        equ 1
T_KOOPA         equ 2
T_MUSH          equ 3
S_WAIT          equ 0
S_WALK          equ 1
S_FLAT          equ 2
S_SHELL         equ 4                   ; stationary shell
S_SLIDE         equ 5                   ; sliding shell
MASK_WALKERS    equ 2                   ; bit (1 << S_WALK)
MASK_KILLABLE   equ 18                  ; bits for S_WALK and S_SHELL

; ----------------------------------------------------------------------
;  Small macros that only save typing (they expand to PUSH + CALL)
; ----------------------------------------------------------------------
%macro FILLRECT 5                       ; x, y, w, h, colour
        push    word %1
        push    word %2
        push    word %3
        push    word %4
        push    word %5
        call    FillRect
%endmacro
%macro PRINT 5                          ; x, y, string, colour, scale
        push    word %1
        push    word %2
        push    word %3
        push    word %4
        push    word %5
        call    DrawText
%endmacro
%macro PRINTC 4                         ; y, string, colour, scale (centred)
        push    word %1
        push    word %2
        push    word %3
        push    word %4
        call    DrawCentered
%endmacro
%macro NUMBER 4                         ; low word, high word, digits, buffer
        push    word %1
        push    word %2
        push    word %3
        push    word %4
        call    NumToText
%endmacro
%macro BOX 6                            ; x, y, w, h, border, fill
        push    word %1
        push    word %2
        push    word %3
        push    word %4
        push    word %5
        push    word %6
        call    DrawBox
%endmacro

; ======================================================================
;  MODULE 1 : program entry, memory set-up, main loop, clean exit
; ======================================================================

; ----------------------------------------------------------------------
;  Name              : main
;  Purpose           : Program entry point; resizes .COM memory block,
;                      allocates 64,000-byte off-screen frame buffer,
;                      converts graphics/map data, hooks INT 08h/09h,
;                      sets VGA Mode 13h, and runs the main game loop.
;  Inputs            : CS = DS = ES = PSP segment (set by DOS).
;  Outputs           : None (exits via Shutdown or no_memory).
;  Registers Changed : AX, BX, DX, ES (terminates on exit).
; ----------------------------------------------------------------------
main:
        mov     ax, cs
        mov     ds, ax
        mov     es, ax
        cld

        ; --- memory: keep only our 64 KB, then ask DOS for the frame buffer
        mov     bx, 1000h
        mov     ah, 4Ah                 ; shrink our memory block
        int     21h
        jnc     .memory_ok1
        jmp     no_memory
.memory_ok1:
        mov     bx, FB_PARAS
        mov     ah, 48h                 ; allocate a new block
        int     21h
        jnc     .memory_ok2
        jmp     no_memory
.memory_ok2:
        mov     [fb_seg], ax            ; AX = segment of the frame buffer

        call    ConvertGfx              ; sprite art text -> colour numbers
        call    ConvertMap              ; level text      -> tile codes

        ; --- remember the old interrupt vectors, install our handlers
        mov     ax, 3509h
        int     21h
        mov     [old_int09], bx
        mov     [old_int09+2], es
        mov     ax, 3508h
        int     21h
        mov     [old_int08], bx
        mov     [old_int08+2], es
        mov     ax, cs
        mov     es, ax
        mov     dx, KeyboardISR
        mov     ax, 2509h
        int     21h
        mov     dx, TimerISR
        mov     ax, 2508h
        int     21h

        ; --- timer chip: about 27.3 ticks per second (divisor 43691)
        cli
        mov     al, 36h
        out     43h, al
        mov     ax, 43691
        out     40h, al
        mov     al, ah
        out     40h, al
        sti

        mov     ax, 13h                 ; VGA 320x200, 256 colours
        int     10h
        call    SetPalette
        call    GetFont

        mov     word [game_state], ST_TITLE
        mov     ax, [tick_count]
        mov     [last_tick], ax

.frame:
        cmp     word [game_state], ST_EXIT
        je      .quit
        call    WaitForTick             ; step 1 of every frame
        mov     bx, [game_state]
        shl     bx, 1
        call    word [state_table+bx]   ; jump table indexed by the state
        jmp     .frame
.quit:
        jmp     Shutdown

no_memory:
        mov     dx, s_nomem
        mov     ah, 09h
        int     21h
        mov     ax, 4C01h
        int     21h

; ----------------------------------------------------------------------
;  Name              : Shutdown
;  Purpose           : Single unified exit path; restores PIT timer to
;                      18.2 Hz, restores original INT 09h and INT 08h
;                      vectors, resets 80x25 text mode, and exits to DOS.
;  Inputs            : [old_int09], [old_int08].
;  Outputs           : Returns exit code 0 to DOS via INT 21h / AH=4Ch.
;  Registers Changed : AX, DX, DS (terminates program).
; ----------------------------------------------------------------------
Shutdown:
        cli
        mov     al, 36h                 ; timer back to 18.2 Hz (divisor 0)
        out     43h, al
        xor     al, al
        out     40h, al
        out     40h, al
        push    ds
        lds     dx, [old_int09]
        mov     ax, 2509h
        int     21h
        pop     ds
        push    ds
        lds     dx, [old_int08]
        mov     ax, 2508h
        int     21h
        pop     ds
        sti
        mov     ax, 3                   ; text mode
        int     10h
        mov     ax, 4C00h               ; back to DOS
        int     21h

; ======================================================================
;  MODULE 7 : keyboard interrupt handler (INT 09h)
;  Keeps keys[] (1 = held) and keyhit[] (1 = newly pressed, until used).
; ======================================================================

; ----------------------------------------------------------------------
;  Name              : KeyboardISR
;  Purpose           : Hardware keyboard interrupt handler (INT 09h);
;                      decodes make/break scan codes from port 60h,
;                      handles E0h prefixes, and updates keys[]/keyhit[].
;  Inputs            : Raw scan code byte from I/O port 60h.
;  Outputs           : Updates [cs:keys+bx], [cs:keyhit+bx], [cs:e0_flag];
;                      sends EOI (20h) to PIC port 20h.
;  Registers Changed : None (AX, BX, and flags preserved).
; ----------------------------------------------------------------------
KeyboardISR:
        push    ax
        push    bx
        in      al, 60h                 ; scan code from the keyboard port
        cmp     al, 0E0h                ; prefix of the grey arrow keys
        jne     .code
        mov     byte [cs:e0_flag], 1    ; just remember it and ignore the byte
        jmp     .eoi
.code:
        mov     bl, al
        and     bl, 7Fh                 ; remove the "release" bit
        xor     bh, bh                  ; bx = key number
        cmp     byte [cs:e0_flag], 0
        je      .normal
        mov     byte [cs:e0_flag], 0
        cmp     bl, 2Ah                 ; fake shift sent with arrows
        je      .eoi
        cmp     bl, 36h
        je      .eoi
.normal:
        test    al, 80h
        jnz     .release
        cmp     byte [cs:keys+bx], 0
        jne     .eoi                    ; key repeat: already held
        mov     byte [cs:keys+bx], 1
        mov     byte [cs:keyhit+bx], 1
        jmp     .eoi
.release:
        mov     byte [cs:keys+bx], 0
.eoi:
        mov     al, 20h                 ; tell the interrupt controller we are done
        out     20h, al
        pop     bx
        pop     ax
        iret

; ======================================================================
;  MODULE 8 : timer interrupt handler (INT 08h)
;  Counts ticks. Two ticks out of three are passed on to the original
;  BIOS handler so the DOS clock still runs at the right speed.
; ======================================================================

; ----------------------------------------------------------------------
;  Name              : TimerISR
;  Purpose           : Hardware timer ISR (INT 08h); increments tick_count
;                      at ~27.3 Hz and chains 2 of every 3 ticks to the
;                      original BIOS handler so the DOS clock stays accurate.
;  Inputs            : Hardware IRQ0 interrupt.
;  Outputs           : Increments [cs:tick_count], updates [cs:chain_phase],
;                      and sends EOI or chains via RETF.
;  Registers Changed : None (AX and flags preserved).
; ----------------------------------------------------------------------
TimerISR:
        push    ax
        inc     word [cs:tick_count]
        inc     byte [cs:chain_phase]
        cmp     byte [cs:chain_phase], 3
        jb      .chain
        mov     byte [cs:chain_phase], 0
        mov     al, 20h                 ; this tick is ours only: send EOI
        out     20h, al
        pop     ax
        iret
.chain:
        pop     ax
        push    word [cs:old_int08+2]   ; far jump to the old handler
        push    word [cs:old_int08]
        retf

; ----------------------------------------------------------------------
;  Name              : WaitForTick
;  Purpose           : Synchronizes the main loop to the ~27.3 Hz timer
;                      tick using HLT while waiting.
;  Inputs            : [tick_count], [last_tick].
;  Outputs           : [tick_elapsed] = ticks since last frame; updates
;                      [last_tick].
;  Registers Changed : None (AX preserved).
; ----------------------------------------------------------------------
WaitForTick:
        push    ax
.again:
        mov     ax, [tick_count]
        cmp     ax, [last_tick]
        jne     .go
        hlt
        jmp     .again
.go:
        sub     ax, [last_tick]
        mov     [tick_elapsed], ax
        mov     ax, [tick_count]
        mov     [last_tick], ax
        pop     ax
        ret

; ----------------------------------------------------------------------
;  Name              : ConsumeKey
;  Purpose           : Tests whether a key was newly pressed since the
;                      last query and clears its one-shot hit flag.
;  Inputs            : [BP+4] = scan code (word).
;  Outputs           : AX = 1 if newly pressed, else 0; clears [keyhit+bx].
;  Registers Changed : AX (cleans 2 bytes from stack).
; ----------------------------------------------------------------------
ConsumeKey:
        push    bp
        mov     bp, sp
        push    bx
        mov     bx, [bp+4]
        mov     al, [keyhit+bx]
        mov     byte [keyhit+bx], 0
        xor     ah, ah
        pop     bx
        pop     bp
        ret     2

; ----------------------------------------------------------------------
;  Name              : FlushHits
;  Purpose           : Clears all 128 bytes of keyhit[] on state changes.
;  Inputs            : None.
;  Outputs           : Zeroes [keyhit..keyhit+127].
;  Registers Changed : None (AX, CX, DI, ES preserved).
; ----------------------------------------------------------------------
FlushHits:
        push    ax
        push    cx
        push    di
        push    es
        mov     ax, ds
        mov     es, ax
        mov     di, keyhit
        mov     cx, 64
        xor     ax, ax
        rep     stosw
        pop     es
        pop     di
        pop     cx
        pop     ax
        ret

; ======================================================================
;  MODULE 2 : video helpers (palette, pixels, rectangles, text)
; ======================================================================

; ----------------------------------------------------------------------
;  Name              : SetPalette
;  Purpose           : Programs custom RGB color entries into the VGA
;                      DAC palette via INT 10h / AX=1010h.
;  Inputs            : [pal_table] (terminated by 0FFh).
;  Outputs           : Updates VGA palette registers 32..38.
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
SetPalette:
        pusha
        mov     si, pal_table
.next:
        mov     bl, [si]                ; colour number (0FFh = end)
        cmp     bl, 0FFh
        je      .done
        xor     bh, bh
        mov     dh, [si+1]              ; red
        mov     ch, [si+2]              ; green
        mov     cl, [si+3]              ; blue
        mov     ax, 1010h
        int     10h
        add     si, 4
        jmp     .next
.done:
        popa
        ret

; ----------------------------------------------------------------------
;  Name              : GetFont
;  Purpose           : Queries the VGA BIOS for the segment:offset pointer
;                      to its built-in 8x8 ROM character font table.
;  Inputs            : None.
;  Outputs           : [font_off] = offset, [font_seg] = segment.
;  Registers Changed : None (PUSHA/POPA, ES preserved).
; ----------------------------------------------------------------------
GetFont:
        pusha
        push    es
        mov     ax, 1130h
        mov     bh, 3                   ; 8x8 font
        int     10h                     ; returns ES:BP
        mov     [font_off], bp
        mov     [font_seg], es
        pop     es
        popa
        ret

; ----------------------------------------------------------------------
;  Name              : PutPixel
;  Purpose           : Plots a single pixel into the off-screen frame
;                      buffer with 320x200 screen boundary clipping.
;  Inputs            : [BP+8] = x, [BP+6] = y, [BP+4] = colour.
;  Outputs           : Writes colour byte to [fb_seg]:(y*320 + x).
;  Registers Changed : None (cleans 6 bytes from stack).
; ----------------------------------------------------------------------
PutPixel:
        push    bp
        mov     bp, sp
        push    ax
        push    bx
        push    di
        push    es
        mov     ax, [bp+8]              ; x
        cmp     ax, 0
        jl      .done
        cmp     ax, SCREEN_W
        jge     .done
        mov     bx, [bp+6]              ; y
        cmp     bx, 0
        jl      .done
        cmp     bx, SCREEN_H
        jge     .done
        mov     di, bx
        shl     di, 8                   ; y * 256
        shl     bx, 6                   ; y * 64
        add     di, bx                  ; y * 320
        add     di, ax                  ; + x
        mov     es, [fb_seg]
        mov     al, [bp+4]
        mov     [es:di], al
.done:
        pop     es
        pop     di
        pop     bx
        pop     ax
        pop     bp
        ret     6

; ----------------------------------------------------------------------
;  Name              : FillRect
;  Purpose           : Draws a solid filled rectangle into [fb_seg],
;                      clipped to all four screen edges.
;  Inputs            : [BP+12] = x, [BP+10] = y, [BP+8] = w, [BP+6] = h,
;                      [BP+4] = colour.
;  Outputs           : Fills clipped pixel spans in [fb_seg] via STOSB.
;  Registers Changed : None (cleans 10 bytes from stack).
; ----------------------------------------------------------------------
FillRect:
        push    bp
        mov     bp, sp
        pusha
        push    es
        mov     es, [fb_seg]
        mov     dx, [bp+6]              ; rows left
        mov     bx, [bp+10]             ; current y
.row:
        cmp     dx, 0
        jle     .done
        cmp     bx, 0
        jl      .nextrow
        cmp     bx, SCREEN_H
        jge     .done
        mov     ax, [bp+12]             ; left end
        mov     cx, ax
        add     cx, [bp+8]              ; right end (x + w)
        cmp     ax, 0
        jge     .leftok
        xor     ax, ax
.leftok:
        cmp     cx, SCREEN_W
        jle     .rightok
        mov     cx, SCREEN_W
.rightok:
        sub     cx, ax                  ; width after clipping
        jle     .nextrow
        mov     di, bx
        shl     di, 8
        push    bx
        shl     bx, 6
        add     di, bx
        pop     bx
        add     di, ax
        mov     al, [bp+4]
        rep     stosb
.nextrow:
        inc     bx
        dec     dx
        jmp     .row
.done:
        pop     es
        popa
        pop     bp
        ret     10

; ----------------------------------------------------------------------
;  Name              : DrawBox
;  Purpose           : Draws a filled UI dialog box with a 3-pixel border.
;  Inputs            : [BP+14] = x, [BP+12] = y, [BP+10] = w, [BP+8] = h,
;                      [BP+6] = border colour, [BP+4] = fill colour.
;  Outputs           : Renders bordered rectangle into [fb_seg].
;  Registers Changed : None (cleans 12 bytes from stack).
; ----------------------------------------------------------------------
DrawBox:
        push    bp
        mov     bp, sp
        push    ax
        push    word [bp+14]
        push    word [bp+12]
        push    word [bp+10]
        push    word [bp+8]
        push    word [bp+6]
        call    FillRect
        mov     ax, [bp+14]
        add     ax, 3
        push    ax
        mov     ax, [bp+12]
        add     ax, 3
        push    ax
        mov     ax, [bp+10]
        sub     ax, 6
        push    ax
        mov     ax, [bp+8]
        sub     ax, 6
        push    ax
        push    word [bp+4]
        call    FillRect
        pop     ax
        pop     bp
        ret     12

; ----------------------------------------------------------------------
;  Name              : DrawChar
;  Purpose           : Renders one 8x8 BIOS ROM font glyph scaled by an
;                      integer factor into the off-screen frame buffer.
;  Inputs            : [BP+12] = x, [BP+10] = y, [BP+8] = ASCII code,
;                      [BP+6] = colour, [BP+4] = scale.
;  Outputs           : Copies glyph to [glyph_buf] and draws scaled blocks.
;  Registers Changed : None (cleans 10 bytes from stack).
; ----------------------------------------------------------------------
DrawChar:
        push    bp
        mov     bp, sp
        pusha
        push    es
        push    ds
        mov     ax, [bp+8]              ; character code
        and     ax, 7Fh
        shl     ax, 3                   ; 8 bytes per character
        mov     si, [font_off]
        add     si, ax
        mov     dx, [font_seg]
        mov     ax, ds
        mov     es, ax                  ; copy goes into our own segment
        mov     di, glyph_buf
        mov     ds, dx                  ; read from the BIOS font segment
        mov     cx, 4
        rep     movsw                   ; 8 bytes -> glyph_buf
        pop     ds
        mov     di, [bp+10]             ; screen y of the current font row
        xor     bx, bx                  ; font row 0..7
.rowloop:
        mov     dl, [glyph_buf+bx]
        mov     si, [bp+12]             ; screen x of the current column
        mov     cx, 8
.colloop:
        test    dl, 80h
        jz      .blank
        push    si
        push    di
        push    word [bp+4]
        push    word [bp+4]
        push    word [bp+6]
        call    FillRect
.blank:
        shl     dl, 1
        add     si, [bp+4]
        dec     cx
        jnz     .colloop
        add     di, [bp+4]
        inc     bx
        cmp     bx, 8
        jb      .rowloop
        pop     es
        popa
        pop     bp
        ret     10

; ----------------------------------------------------------------------
;  Name              : DrawText
;  Purpose           : Renders a null-terminated ASCII string horizontally.
;  Inputs            : [BP+12] = x, [BP+10] = y, [BP+8] = string pointer,
;                      [BP+6] = colour, [BP+4] = scale.
;  Outputs           : Draws each character via DrawChar spaced by 8*scale.
;  Registers Changed : None (cleans 10 bytes from stack).
; ----------------------------------------------------------------------
DrawText:
        push    bp
        mov     bp, sp
        pusha
        mov     si, [bp+8]
        mov     di, [bp+12]             ; current x
.next:
        mov     al, [si]
        cmp     al, 0
        je      .done
        xor     ah, ah
        push    di
        push    word [bp+10]
        push    ax
        push    word [bp+6]
        push    word [bp+4]
        call    DrawChar
        mov     ax, [bp+4]
        shl     ax, 3
        add     di, ax
        inc     si
        jmp     .next
.done:
        popa
        pop     bp
        ret     10

; ----------------------------------------------------------------------
;  Name              : DrawCentered
;  Purpose           : Horizontally centers and renders a null-terminated
;                      string across the 320-pixel screen width.
;  Inputs            : [BP+10] = y, [BP+8] = string pointer,
;                      [BP+6] = colour, [BP+4] = scale.
;  Outputs           : Computes centered X and calls DrawText.
;  Registers Changed : None (cleans 8 bytes from stack).
; ----------------------------------------------------------------------
DrawCentered:
        push    bp
        mov     bp, sp
        pusha
        mov     si, [bp+8]
        xor     cx, cx                  ; count the characters
.len:
        cmp     byte [si], 0
        je      .got
        inc     si
        inc     cx
        jmp     .len
.got:
        mov     ax, cx
        shl     ax, 3                   ; 8 pixels per character
        mul     word [bp+4]             ; times the scale
        mov     bx, SCREEN_W
        sub     bx, ax
        shr     bx, 1                   ; left x so the text is centred
        push    bx
        push    word [bp+10]
        push    word [bp+8]
        push    word [bp+6]
        push    word [bp+4]
        call    DrawText
        popa
        pop     bp
        ret     8

; ----------------------------------------------------------------------
;  Name              : NumToText
;  Purpose           : Converts an unsigned 32-bit integer into a fixed-
;                      width, zero-padded, null-terminated ASCII string.
;  Inputs            : [BP+10] = low word, [BP+8] = high word,
;                      [BP+6] = digits, [BP+4] = buffer pointer.
;  Outputs           : Writes ASCII decimal digits + 0 terminator to buffer.
;  Registers Changed : None (cleans 8 bytes from stack).
; ----------------------------------------------------------------------
NumToText:
        push    bp
        mov     bp, sp
        pusha
        mov     si, [bp+8]              ; high word
        mov     di, [bp+10]             ; low word
        mov     cx, [bp+6]              ; number of digits
        mov     bx, 10
.divide:
        mov     ax, si
        xor     dx, dx
        div     bx                      ; high / 10
        mov     si, ax
        mov     ax, di
        div     bx                      ; (remainder:low) / 10
        mov     di, ax
        push    dx                      ; remainder = next digit
        dec     cx
        jnz     .divide
        mov     bx, [bp+4]              ; destination text
        mov     cx, [bp+6]
.store:
        pop     ax
        add     al, '0'
        mov     [bx], al
        inc     bx
        dec     cx
        jnz     .store
        mov     byte [bx], 0
        popa
        pop     bp
        ret     8

; ----------------------------------------------------------------------
;  Name              : ConvertGfx
;  Purpose           : Converts ASCII sprite art characters into VGA
;                      palette indices using pal_chars -> pal_vals once
;                      at program startup.
;  Inputs            : [gfx_start..gfx_end-1], [pal_chars], [pal_vals].
;  Outputs           : Replaces character bytes in-place with color indices.
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
ConvertGfx:
        pusha
        mov     si, gfx_start
        mov     bp, GFX_BYTES
.next:
        mov     al, [si]
        mov     di, pal_chars
        mov     cx, PAL_COUNT
        repne   scasb                   ; look the character up
        jne     .unknown
        mov     bx, PAL_COUNT-1
        sub     bx, cx                  ; position in the table
        mov     al, [pal_vals+bx]
        jmp     .store
.unknown:
        xor     al, al
.store:
        mov     [si], al
        inc     si
        dec     bp
        jnz     .next
        popa
        ret

; ----------------------------------------------------------------------
;  Name              : ConvertMap
;  Purpose           : Converts the 60x12 ASCII level_text layout into
;                      numeric tile codes in map_orig at startup.
;  Inputs            : [level_text], [tile_chars].
;  Outputs           : Populates 720 bytes of [map_orig] with tile codes.
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
ConvertMap:
        pusha
        mov     si, level_text
        mov     bx, map_orig
        mov     bp, MAP_SIZE
.next:
        mov     al, [si]
        mov     di, tile_chars
        mov     cx, TILE_CHAR_COUNT
        repne   scasb
        jne     .sky
        mov     ax, TILE_CHAR_COUNT-1
        sub     ax, cx                  ; position = tile code
        jmp     .store
.sky:
        xor     ax, ax
.store:
        mov     [bx], al
        inc     si
        inc     bx
        dec     bp
        jnz     .next
        popa
        ret

; ----------------------------------------------------------------------
;  Name              : ClearFrame
;  Purpose           : Fills the entire 64,000-byte off-screen frame buffer
;                      with the sky color using word string writes.
;  Inputs            : [fb_seg], SKY_WORD (2121h).
;  Outputs           : Writes 32,000 words to [fb_seg]:0000 via REP STOSW.
;  Registers Changed : None.
; ----------------------------------------------------------------------
ClearFrame:
        push    ax
        push    cx
        push    di
        push    es
        mov     es, [fb_seg]
        xor     di, di
        mov     cx, 32000
        mov     ax, SKY_WORD
        cld
        rep     stosw
        pop     es
        pop     di
        pop     cx
        pop     ax
        ret

; ----------------------------------------------------------------------
;  Name              : FlipScreen
;  Purpose           : Copies the completed 64,000-byte off-screen frame
;                      buffer to VGA video segment 0A000h in one pass.
;  Inputs            : [fb_seg].
;  Outputs           : Copies 32,000 words to 0A000h:0000 via REP MOVSW.
;  Registers Changed : None.
; ----------------------------------------------------------------------
FlipScreen:
        push    ax
        push    cx
        push    si
        push    di
        push    ds
        push    es
        mov     ax, [fb_seg]
        mov     ds, ax
        mov     ax, 0A000h
        mov     es, ax
        xor     si, si
        xor     di, di
        mov     cx, 32000
        cld
        rep     movsw
        pop     es
        pop     ds
        pop     di
        pop     si
        pop     cx
        pop     ax
        ret

; ----------------------------------------------------------------------
;  Name              : DrawSprite
;  Purpose           : Blits a 16x16 sprite bitmap into [fb_seg] with
;                      color 0 transparency, four-edge clipping, optional
;                      horizontal mirroring, and optional checkerboard fade.
;  Inputs            : [BP+10] = x, [BP+8] = y, [BP+6] = bitmap address,
;                      [BP+4] = flags (FLAG_MIRROR, FLAG_HALF).
;  Outputs           : Writes visible non-zero sprite pixels into [fb_seg].
;  Registers Changed : None (cleans 8 bytes from stack).
; ----------------------------------------------------------------------
DrawSprite:
        push    bp
        mov     bp, sp
        pusha
        push    es
        mov     es, [fb_seg]
        mov     si, [bp+6]              ; bitmap
        mov     bx, [bp+8]              ; screen y of this row
        mov     dx, 16                  ; rows left
.row:
        cmp     bx, 0
        jl      .nextrow
        cmp     bx, SCREEN_H
        jge     .done
        xor     cx, cx                  ; column 0..15
.col:
        mov     di, cx
        test    word [bp+4], FLAG_MIRROR
        jz      .normal
        mov     di, 15
        sub     di, cx
.normal:
        add     di, si                  ; di = address of this pixel's colour
        mov     al, [di]                ; colour of this pixel
        cmp     al, 0
        je      .nextcol
        mov     di, [bp+10]
        add     di, cx                  ; screen x
        cmp     di, 0
        jl      .nextcol
        cmp     di, SCREEN_W
        jge     .nextcol
        test    word [bp+4], FLAG_HALF
        jz      .plot
        push    ax
        mov     ax, di
        add     ax, bx
        test    al, 1                   ; checkerboard
        pop     ax
        jnz     .nextcol
.plot:
        push    bx
        push    ax
        mov     ax, bx
        shl     ax, 8
        shl     bx, 6
        add     ax, bx                  ; y * 320
        add     di, ax
        pop     ax
        pop     bx
        mov     [es:di], al
.nextcol:
        inc     cx
        cmp     cx, 16
        jb      .col
.nextrow:
        add     si, 16
        inc     bx
        dec     dx
        jnz     .row
.done:
        pop     es
        popa
        pop     bp
        ret     8

; ======================================================================
;  MODULE 3 : level map access
; ======================================================================

; ----------------------------------------------------------------------
;  Name              : TileOffset
;  Purpose           : Computes the linear array index (row*60 + column)
;                      of the map tile containing world pixel (px, py).
;  Inputs            : [BP+6] = px, [BP+4] = py.
;  Outputs           : AX = tile byte offset (0..719).
;  Registers Changed : AX (cleans 4 bytes from stack).
; ----------------------------------------------------------------------
TileOffset:
        push    bp
        mov     bp, sp
        push    bx
        mov     bx, [bp+4]              ; py
        shr     bx, 4                   ; row
        mov     ax, bx
        shl     ax, 6
        shl     bx, 2
        sub     ax, bx                  ; row * 60
        mov     bx, [bp+6]              ; px
        shr     bx, 4                   ; column
        add     ax, bx
        pop     bx
        pop     bp
        ret     4

; ----------------------------------------------------------------------
;  Name              : GetTile
;  Purpose           : Returns the tile code from [map_work] at world
;                      pixel (px, py), treating left/right out-of-bounds
;                      as solid wall (1) and top/bottom as sky (0).
;  Inputs            : [BP+6] = px, [BP+4] = py.
;  Outputs           : AX = tile code (0..12).
;  Registers Changed : AX (cleans 4 bytes from stack).
; ----------------------------------------------------------------------
GetTile:
        push    bp
        mov     bp, sp
        push    bx
        push    si
        mov     ax, [bp+6]              ; px
        cmp     ax, 0
        jl      .wall
        cmp     ax, LEVEL_PIX
        jge     .wall
        mov     bx, [bp+4]              ; py
        cmp     bx, 0
        jl      .air
        cmp     bx, 192
        jge     .air
        shr     ax, 4
        mov     si, ax                  ; column
        shr     bx, 4                   ; row
        mov     ax, bx
        shl     ax, 6
        shl     bx, 2
        sub     ax, bx                  ; row * 60
        mov     bx, ax
        mov     al, [map_work+bx+si]    ; based-indexed addressing
        xor     ah, ah
        jmp     .out
.wall:
        mov     ax, 1
        jmp     .out
.air:
        xor     ax, ax
.out:
        pop     si
        pop     bx
        pop     bp
        ret     4

; ----------------------------------------------------------------------
;  Name              : IsSolid
;  Purpose           : Checks if the map tile at world pixel (px, py)
;                      is solid (tile codes 1..10).
;  Inputs            : [BP+6] = px, [BP+4] = py.
;  Outputs           : AX = 1 if solid, else AX = 0.
;  Registers Changed : AX (cleans 4 bytes from stack).
; ----------------------------------------------------------------------
IsSolid:
        push    bp
        mov     bp, sp
        push    word [bp+6]
        push    word [bp+4]
        call    GetTile
        cmp     al, 1
        jb      .no
        cmp     al, 10
        ja      .no
        mov     ax, 1
        jmp     .out
.no:
        xor     ax, ax
.out:
        pop     bp
        ret     4

; ----------------------------------------------------------------------
;  Name              : DrawTile
;  Purpose           : Draws one 16x16 map tile at screen coordinates (x, y).
;  Inputs            : [BP+8] = tile code, [BP+6] = screen x, [BP+4] = screen y.
;  Outputs           : Blits tile sprite into [fb_seg].
;  Registers Changed : None (cleans 6 bytes from stack).
; ----------------------------------------------------------------------
DrawTile:
        push    bp
        mov     bp, sp
        push    ax
        push    bx
        mov     bx, [bp+8]
        shl     bx, 1
        mov     ax, [tile_addr+bx]
        push    word [bp+6]
        push    word [bp+4]
        push    ax
        push    word 0
        call    DrawSprite
        pop     bx
        pop     ax
        pop     bp
        ret     6

; ----------------------------------------------------------------------
;  Name              : DrawMap
;  Purpose           : Draws the visible 20 tile columns plus 1 partial
;                      scrolling column offset by -(camera_x mod 16).
;  Inputs            : [camera_x], [map_work].
;  Outputs           : Renders non-sky tiles into [fb_seg] (row 11 ground
;                      uses grassless dirt tile 13).
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
DrawMap:
        pusha
        mov     ax, [camera_x]
        mov     dx, ax
        and     dx, 15                  ; pixel offset of the first column
        shr     ax, 4
        mov     [first_col], ax
        xor     bx, bx                  ; screen column 0..20
.col:
        mov     ax, [first_col]
        add     ax, bx
        cmp     ax, MAP_COLS
        jae     .done
        mov     si, ax                  ; map index of row 0 in this column
        xor     di, di                  ; pixel y of the row
        mov     cx, MAP_ROWS
.row:
        mov     al, [map_work+si]
        cmp     al, TILE_SKY
        je      .nexttile
        xor     ah, ah
        cmp     cx, 1                   ; last map row (row 11)?
        jne     .usecode
        cmp     al, TILE_GROUND
        jne     .usecode
        mov     al, 13                  ; ground without grass = dirt picture
.usecode:
        push    ax                      ; tile code
        mov     ax, bx
        shl     ax, 4
        sub     ax, dx                  ; screen x
        push    ax
        push    di                      ; screen y
        call    DrawTile
.nexttile:
        add     si, MAP_COLS
        add     di, TILE
        dec     cx
        jnz     .row
        inc     bx
        cmp     bx, 21
        jb      .col
.done:
        popa
        ret

; ======================================================================
;  MODULE 13 (part) : score, lives, health
; ======================================================================

; ----------------------------------------------------------------------
;  Name              : AddScore
;  Purpose           : Adds 16-bit points to the 32-bit score using
;                      ADD/ADC and clamps the total to 999,999 (0F423Fh).
;  Inputs            : [BP+4] = points to add (unsigned word).
;  Outputs           : Updates [score_lo] and [score_hi].
;  Registers Changed : None (cleans 2 bytes from stack).
; ----------------------------------------------------------------------
AddScore:
        push    bp
        mov     bp, sp
        push    ax
        mov     ax, [bp+4]
        add     [score_lo], ax
        adc     word [score_hi], 0
        cmp     word [score_hi], 0Fh    ; 999999 = 0F423Fh
        jb      .ok
        ja      .clamp
        cmp     word [score_lo], 423Fh
        jbe     .ok
.clamp:
        mov     word [score_hi], 0Fh
        mov     word [score_lo], 423Fh
.ok:
        pop     ax
        pop     bp
        ret     2

; ----------------------------------------------------------------------
;  Name              : GiveLife
;  Purpose           : Increments Mario's lives by 1, capped at 99.
;  Inputs            : [lives].
;  Outputs           : Increments [lives] if < 99.
;  Registers Changed : None.
; ----------------------------------------------------------------------
GiveLife:
        cmp     word [lives], 99
        jae     .no
        inc     word [lives]
.no:
        ret

; ----------------------------------------------------------------------
;  Name              : CollectCoin
;  Purpose           : Awards +200 points, increments [coins], and grants
;                      a 1-UP (resetting coins to 0) on the 100th coin.
;  Inputs            : [coins].
;  Outputs           : Updates score, [coins], and [lives].
;  Registers Changed : None.
; ----------------------------------------------------------------------
CollectCoin:
        push    word 200
        call    AddScore
        inc     word [coins]
        cmp     word [coins], 100
        jb      .ok
        mov     word [coins], 0
        call    GiveLife
.ok:
        ret

; ----------------------------------------------------------------------
;  Name              : SetHealth
;  Purpose           : Sets Mario's HP (1 = Small, 2 = Super) and updates
;                      [form] (0 = Small, 1 = Super) while feet stay fixed.
;  Inputs            : [BP+4] = target HP (1 or 2).
;  Outputs           : Updates [hp] and [form].
;  Registers Changed : None (cleans 2 bytes from stack).
; ----------------------------------------------------------------------
SetHealth:
        push    bp
        mov     bp, sp
        push    ax
        mov     al, [bp+4]
        mov     [hp], al
        dec     al
        mov     [form], al              ; 0 = small, 1 = super
        pop     ax
        pop     bp
        ret     2

; ----------------------------------------------------------------------
;  Name              : MarioHeight
;  Purpose           : Returns Mario's current height in pixels (16 or 32)
;                      so top Y is always computed as y_feet - height.
;  Inputs            : [form].
;  Outputs           : AX = 16 (Small) or AX = 32 (Super).
;  Registers Changed : AX.
; ----------------------------------------------------------------------
MarioHeight:
        mov     ax, 16
        cmp     byte [form], 0
        je      .small
        mov     ax, 32
.small:
        ret

; ======================================================================
;  MODULE 9 : player movement and physics
; ======================================================================

; ----------------------------------------------------------------------
;  Name              : UpdateMario
;  Purpose           : Step 3 of gameplay frame; records [mario_prev_y]
;                      and updates horizontal speed, jump/gravity, and X/Y.
;  Inputs            : Hero state variables and keyboard state.
;  Outputs           : Updates [mario_prev_y], [mario_x], [mario_y],
;                      [mario_vx], [mario_vy], and [on_ground].
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
UpdateMario:
        pusha
        mov     ax, [mario_y]
        mov     [mario_prev_y], ax      ; needed later for the stomp test
        call    MarioHorizontal
        call    MarioJumpGravity
        call    MarioMoveX
        call    MarioMoveY
        popa
        ret

; ----------------------------------------------------------------------
;  Name              : MarioHorizontal
;  Purpose           : Computes horizontal 8.8 acceleration, sprint speed
;                      cap (Left Shift), reverse braking, and friction.
;  Inputs            : [keys+KEY_LEFT], [keys+KEY_RIGHT], [keys+KEY_LSHIFT],
;                      [mario_vx].
;  Outputs           : Updates [mario_vx] and [facing].
;  Registers Changed : None.
; ----------------------------------------------------------------------
MarioHorizontal:
        push    ax
        push    bx
        mov     bx, WALK_MAX
        cmp     byte [keys+KEY_LSHIFT], 0
        je      .limit
        mov     bx, RUN_MAX
.limit:
        mov     al, [keys+KEY_RIGHT]
        mov     ah, [keys+KEY_LEFT]
        cmp     al, ah
        je      .friction               ; none or both keys
        cmp     al, 0
        je      .goleft
        mov     byte [facing], 0        ; --- right
        mov     ax, [mario_vx]
        cmp     ax, 0
        jl      .brakeR
        add     ax, ACCEL
        cmp     ax, bx
        jle     .saveR
        mov     ax, bx
        jmp     .saveR
.brakeR:
        add     ax, BRAKE               ; turning round is faster
.saveR:
        mov     [mario_vx], ax
        jmp     .out
.goleft:
        mov     byte [facing], 1
        mov     ax, [mario_vx]
        cmp     ax, 0
        jg      .brakeL
        sub     ax, ACCEL
        neg     bx
        cmp     ax, bx
        jge     .saveL
        mov     ax, bx
        jmp     .saveL
.brakeL:
        sub     ax, BRAKE
.saveL:
        mov     [mario_vx], ax
        jmp     .out
.friction:
        mov     ax, [mario_vx]
        cmp     ax, 0
        jg      .fricpos
        jl      .fricneg
        jmp     .out
.fricpos:
        sub     ax, FRICTION
        jge     .saveF
        xor     ax, ax
        jmp     .saveF
.fricneg:
        add     ax, FRICTION
        jle     .saveF
        xor     ax, ax
.saveF:
        mov     [mario_vx], ax
.out:
        pop     bx
        pop     ax
        ret

; ----------------------------------------------------------------------
;  Name              : MarioJumpGravity
;  Purpose           : Triggers ground jumps on new Space press, applies
;                      variable jump height cut-off, and adds gravity.
;  Inputs            : [keys+KEY_SPACE], [jump_prev], [on_ground],
;                      [jump_active], [mario_vy].
;  Outputs           : Updates [mario_vy], [on_ground], [jump_active],
;                      and [jump_prev].
;  Registers Changed : None.
; ----------------------------------------------------------------------
MarioJumpGravity:
        push    ax
        cmp     byte [keys+KEY_SPACE], 0
        je      .released
        cmp     byte [jump_prev], 0
        jne     .gravity                ; Space was already down
        cmp     byte [on_ground], 0
        je      .gravity                ; no double jump
        mov     word [mario_vy], JUMP_START
        mov     byte [on_ground], 0
        mov     byte [jump_active], 1
        jmp     .gravity
.released:
        cmp     byte [jump_active], 0
        je      .gravity
        cmp     word [mario_vy], 0
        jge     .gravity
        cmp     word [mario_vy], JUMP_CUT
        jge     .gravity                ; already slower than the cut-off
        mov     word [mario_vy], JUMP_CUT   ; variable jump height
.gravity:
        mov     al, [keys+KEY_SPACE]
        mov     [jump_prev], al
        mov     ax, [mario_vy]
        add     ax, GRAVITY
        cmp     ax, MAX_FALL
        jle     .store
        mov     ax, MAX_FALL
.store:
        mov     [mario_vy], ax
        pop     ax
        ret

; ----------------------------------------------------------------------
;  Name              : MarioProbeColumn
;  Purpose           : Probes feet, midpoint, and head at world column X
;                      to check for horizontal solid tile collisions.
;  Inputs            : [BP+4] = world X column to probe.
;  Outputs           : AX = 1 if any of feet/middle/head is solid, else 0.
;  Registers Changed : AX (cleans 2 bytes from stack).
; ----------------------------------------------------------------------
MarioProbeColumn:
        push    bp
        mov     bp, sp
        push    bx
        push    cx
        call    MarioHeight
        mov     cx, ax                  ; cx = height
        push    word [bp+4]
        mov     ax, [mario_y]
        dec     ax                      ; last pixel row of the feet
        push    ax
        call    IsSolid
        cmp     ax, 0
        jne     .yes
        push    word [bp+4]
        mov     ax, [mario_y]
        mov     bx, cx
        shr     bx, 1
        sub     ax, bx                  ; middle
        push    ax
        call    IsSolid
        cmp     ax, 0
        jne     .yes
        push    word [bp+4]
        mov     ax, [mario_y]
        sub     ax, cx                  ; head
        push    ax
        call    IsSolid
        jmp     .out
.yes:
        mov     ax, 1
.out:
        pop     cx
        pop     bx
        pop     bp
        ret     2

; ----------------------------------------------------------------------
;  Name              : MarioMoveX
;  Purpose           : Adds 8.8 velocity [mario_vx] to [mario_x]:[mario_xf]
;                      and snaps Mario flush against any wall hit.
;  Inputs            : [mario_x], [mario_xf], [mario_vx].
;  Outputs           : Updates [mario_x], [mario_xf], and zeroes [mario_vx]
;                      on wall collision.
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
MarioMoveX:
        pusha
        mov     ax, [mario_vx]
        mov     bl, al                  ; fraction
        mov     al, ah                  ; whole pixels (signed)
        cbw
        add     [mario_xf], bl
        adc     [mario_x], ax           ; carry of the fraction joins in
        cmp     word [mario_vx], 0
        jl      .left
        jg      .right
        jmp     .done
.right:
        mov     ax, [mario_x]
        add     ax, 13                  ; right edge of the 12-pixel hitbox
        push    ax
        call    MarioProbeColumn
        cmp     ax, 0
        je      .done
        mov     ax, [mario_x]
        add     ax, 13
        and     ax, 0FFF0h              ; left edge of the wall tile
        sub     ax, 14
        mov     [mario_x], ax
        mov     word [mario_vx], 0
        mov     byte [mario_xf], 0
        jmp     .done
.left:
        mov     ax, [mario_x]
        add     ax, 2                   ; left edge of the hitbox
        push    ax
        call    MarioProbeColumn
        cmp     ax, 0
        je      .done
        mov     ax, [mario_x]
        add     ax, 2
        and     ax, 0FFF0h
        add     ax, 16                  ; right edge of the wall tile
        sub     ax, 2
        mov     [mario_x], ax
        mov     word [mario_vx], 0
        mov     byte [mario_xf], 0
.done:
        popa
        ret

; ----------------------------------------------------------------------
;  Name              : MarioStepY
;  Purpose           : Adds 8.8 vertical velocity [mario_vy] to [mario_y]:[mario_yf].
;  Inputs            : [mario_y], [mario_yf], [mario_vy].
;  Outputs           : Updates [mario_y] and [mario_yf].
;  Registers Changed : None.
; ----------------------------------------------------------------------
MarioStepY:
        push    ax
        push    bx
        mov     ax, [mario_vy]
        mov     bl, al
        mov     al, ah
        cbw
        add     [mario_yf], bl
        adc     [mario_y], ax
        pop     bx
        pop     ax
        ret

; ----------------------------------------------------------------------
;  Name              : MarioMoveY
;  Purpose           : Advances Mario vertically, lands on solid floors,
;                      and triggers center-prioritized head bonks on ceilings.
;  Inputs            : [mario_x], [mario_y], [mario_vy].
;  Outputs           : Updates [mario_y], [mario_vy], [on_ground],
;                      [stomp_chain], [jump_active], and calls HitBlock.
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
MarioMoveY:
        pusha
        mov     byte [on_ground], 0
        call    MarioStepY
        cmp     word [mario_vy], 0
        jl      .rising
        mov     dx, [mario_y]           ; first pixel row under the feet
        mov     bx, [mario_x]
        add     bx, 2
        push    bx
        push    dx
        call    IsSolid
        mov     cx, ax
        mov     bx, [mario_x]
        add     bx, 13
        push    bx
        push    dx
        call    IsSolid
        or      cx, ax
        jnz     .landed                  ; continue only when a floor was found
        jmp     .done                   ; nothing below: still in the air
.landed:
        mov     ax, [mario_y]           ; landed: stand on the tile top
        and     ax, 0FFF0h
        mov     [mario_y], ax
        mov     byte [mario_yf], 0
        mov     word [mario_vy], 0
        mov     byte [on_ground], 1
        mov     word [stomp_chain], 0   ; landing ends the stomp chain
        mov     byte [jump_active], 0
        jmp     .done
.rising:
        call    MarioHeight
        mov     si, ax                  ; si = height
        mov     dx, [mario_y]
        sub     dx, si                  ; dx = top pixel row of the head
        xor     cx, cx                  ; cx = hit flag (0 = none)
        mov     bx, [mario_x]
        add     bx, 8                   ; centre of the head (priority)
        push    bx
        push    dx
        call    IsSolid
        or      cx, ax
        jz      .chk_left
        mov     di, bx                  ; record centre X
.chk_left:
        mov     bx, [mario_x]
        add     bx, 2                   ; left edge of the head
        push    bx
        push    dx
        call    IsSolid
        cmp     ax, 0
        je      .chk_right
        cmp     cx, 0
        jne     .chk_right              ; keep centre if already hit
        mov     cx, 1
        mov     di, bx                  ; record left X
.chk_right:
        mov     bx, [mario_x]
        add     bx, 13                  ; right edge of the head
        push    bx
        push    dx
        call    IsSolid
        cmp     ax, 0
        je      .head_hit
        cmp     cx, 0
        jne     .head_hit               ; keep centre/left if already hit
        mov     cx, 1
        mov     di, bx                  ; record right X
.head_hit:
        cmp     cx, 0
        je      .done
        push    di
        push    dx
        call    HitBlock                ; trigger the block that was actually hit
        mov     ax, dx
        and     ax, 0FFF0h
        add     ax, TILE                ; bottom edge of the tile
        add     ax, si                  ; head just under it
        mov     [mario_y], ax
        mov     byte [mario_yf], 0
        mov     word [mario_vy], 0      ; he starts to fall
        mov     byte [jump_active], 0
.done:
        popa
        ret

; ======================================================================
;  MODULE 12 : blocks, coins, power-ups
; ======================================================================

; ----------------------------------------------------------------------
;  Name              : HitBlock
;  Purpose           : Handles overhead head-bonk actions on bricks (break
;                      if Super +50), coin '?' blocks (+200), and mushroom
;                      '?' blocks (spawn mushroom).
;  Inputs            : [BP+6] = world X, [BP+4] = world Y of hit tile.
;  Outputs           : Updates [map_work], score/coins, or spawns mushroom.
;  Registers Changed : None (cleans 4 bytes from stack).
; ----------------------------------------------------------------------
HitBlock:
        push    bp
        mov     bp, sp
        pusha
        push    word [bp+6]
        push    word [bp+4]
        call    TileOffset
        mov     si, ax
        mov     al, [map_work+si]
        cmp     al, TILE_BRICK
        jne     .qcoin
        cmp     byte [form], 1
        jne     .done                   ; Small Mario only bumps it
        mov     byte [map_work+si], TILE_SKY
        push    word 50
        call    AddScore
        jmp     .done
.qcoin:
        cmp     al, TILE_QCOIN
        jne     .qmush
        mov     byte [map_work+si], TILE_EMPTY
        call    CollectCoin
        jmp     .done
.qmush:
        cmp     al, TILE_QMUSH
        jne     .done
        mov     byte [map_work+si], TILE_EMPTY
        mov     ax, [bp+6]
        and     ax, 0FFF0h              ; left edge of the block
        mov     bx, [bp+4]
        and     bx, 0FFF0h              ; top edge of the block
        push    ax
        push    bx
        call    SpawnMushroom
.done:
        popa
        pop     bp
        ret     4

; ----------------------------------------------------------------------
;  Name              : SpawnMushroom
;  Purpose           : Initializes a Super Mushroom entity in the first
;                      available slot of the [enemies] record table.
;  Inputs            : [BP+6] = spawn X, [BP+4] = spawn feet Y.
;  Outputs           : Populates a free 16-byte record with T_MUSH.
;  Registers Changed : None (cleans 4 bytes from stack).
; ----------------------------------------------------------------------
SpawnMushroom:
        push    bp
        mov     bp, sp
        pusha
        mov     si, enemies
        mov     cx, MAX_ENT
.find:
        cmp     byte [si+E_TYPE], T_NONE
        je      .use
        add     si, E_SIZE
        dec     cx
        jnz     .find
        jmp     .done
.use:
        mov     byte [si+E_TYPE], T_MUSH
        mov     byte [si+E_STATE], S_WALK
        mov     ax, [bp+6]
        mov     [si+E_X], ax
        mov     ax, [bp+4]
        mov     [si+E_Y], ax
        mov     byte [si+E_ACC], 0
        mov     byte [si+E_DIR], 1
        mov     byte [si+E_TIMER], 0
        mov     byte [si+E_GRACE], 0
.done:
        popa
        pop     bp
        ret     4

; ----------------------------------------------------------------------
;  Name              : TouchTile
;  Purpose           : Collects floating coin tiles (+200) and detects
;                      flagpole contact at world pixel (px, py).
;  Inputs            : [BP+6] = px, [BP+4] = py.
;  Outputs           : Clears collected coin in [map_work] or sets
;                      [flag_hit] = 1 and [flag_col].
;  Registers Changed : None (cleans 4 bytes from stack).
; ----------------------------------------------------------------------
TouchTile:
        push    bp
        mov     bp, sp
        pusha
        mov     ax, [bp+6]
        cmp     ax, 0
        jl      .done
        cmp     ax, LEVEL_PIX
        jge     .done
        mov     ax, [bp+4]
        cmp     ax, 0
        jl      .done
        cmp     ax, 192
        jge     .done
        push    word [bp+6]
        push    word [bp+4]
        call    GetTile
        cmp     al, TILE_COIN
        jne     .flag
        push    word [bp+6]
        push    word [bp+4]
        call    TileOffset
        mov     si, ax
        mov     byte [map_work+si], TILE_SKY
        call    CollectCoin
        jmp     .done
.flag:
        cmp     al, TILE_FLAG
        jne     .done
        mov     byte [flag_hit], 1
        mov     ax, [bp+6]
        shr     ax, 4
        mov     [flag_col], ax
.done:
        popa
        pop     bp
        ret     4

; ----------------------------------------------------------------------
;  Name              : TouchRow
;  Purpose           : Calls TouchTile at both left (x+2) and right (x+13)
;                      hitbox edges for world height py.
;  Inputs            : [BP+4] = world Y row to check.
;  Outputs           : Triggers coin collection or flagpole hit if touched.
;  Registers Changed : None (cleans 2 bytes from stack).
; ----------------------------------------------------------------------
TouchRow:
        push    bp
        mov     bp, sp
        push    ax
        mov     ax, [mario_x]
        add     ax, 2
        push    ax
        push    word [bp+4]
        call    TouchTile
        mov     ax, [mario_x]
        add     ax, 13
        push    ax
        push    word [bp+4]
        call    TouchTile
        pop     ax
        pop     bp
        ret     2

; ----------------------------------------------------------------------
;  Name              : MarioTouchTiles
;  Purpose           : Probes feet, midpoint, and head rows of Mario's
;                      hitbox for floating coins and the flagpole.
;  Inputs            : [mario_x], [mario_y], [form].
;  Outputs           : Calls TouchRow at three vertical levels.
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
MarioTouchTiles:
        pusha
        call    MarioHeight
        mov     si, ax
        mov     ax, [mario_y]
        dec     ax
        push    ax
        call    TouchRow
        mov     ax, [mario_y]
        mov     bx, si
        shr     bx, 1
        sub     ax, bx
        push    ax
        call    TouchRow
        mov     ax, [mario_y]
        sub     ax, si
        push    ax
        call    TouchRow
        popa
        ret

; ======================================================================
;  MODULE 10 : rectangle overlap
; ======================================================================

; ----------------------------------------------------------------------
;  Name              : RectOverlap
;  Purpose           : Tests whether two axis-aligned bounding boxes
;                      (rect A and rect B) intersect.
;  Inputs            : [BP+18..12] = ax, ay, aw, ah;
;                      [BP+10..4]  = bx, by, bw, bh.
;  Outputs           : AX = 1 if overlapping, else AX = 0.
;  Registers Changed : AX (cleans 16 bytes from stack).
; ----------------------------------------------------------------------
RectOverlap:
        push    bp
        mov     bp, sp
        mov     ax, [bp+10]
        add     ax, [bp+6]              ; b.x + b.w
        cmp     [bp+18], ax             ; a.x < b.x + b.w ?
        jge     .no
        mov     ax, [bp+18]
        add     ax, [bp+14]             ; a.x + a.w
        cmp     [bp+10], ax
        jge     .no
        mov     ax, [bp+8]
        add     ax, [bp+4]              ; b.y + b.h
        cmp     [bp+16], ax
        jge     .no
        mov     ax, [bp+16]
        add     ax, [bp+12]             ; a.y + a.h
        cmp     [bp+8], ax
        jge     .no
        mov     ax, 1
        jmp     .out
.no:
        xor     ax, ax
.out:
        pop     bp
        ret     16

; ======================================================================
;  MODULE 11 : enemies, shells, mushrooms
; ======================================================================

; ----------------------------------------------------------------------
;  Name              : UpdateEnemies
;  Purpose           : Step 4 of gameplay frame; iterates through all 12
;                      records in [enemies] and updates each active entity.
;  Inputs            : [enemies] table.
;  Outputs           : Updates positions, states, and timers of entities.
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
UpdateEnemies:
        pusha
        mov     si, enemies
        mov     cx, MAX_ENT
.next:
        push    si
        call    UpdateOneEnemy
        add     si, E_SIZE
        dec     cx
        jnz     .next
        popa
        ret

; ----------------------------------------------------------------------
;  Name              : UpdateOneEnemy
;  Purpose           : Updates one entity record: spawn activation, despawn
;                      checks, grace decay, flat timer, fall, walk, shell kills.
;  Inputs            : [BP+4] = pointer to 16-byte entity record.
;  Outputs           : Updates record fields or sets E_TYPE = T_NONE.
;  Registers Changed : None (cleans 2 bytes from stack).
; ----------------------------------------------------------------------
UpdateOneEnemy:
        push    bp
        mov     bp, sp
        pusha
        mov     bx, [bp+4]
        cmp     byte [bx+E_TYPE], T_NONE
        je      .done
        mov     ax, [bx+E_X]
        sub     ax, [camera_x]
        cmp     ax, -32                 ; far left of the screen: remove
        jl      .remove
        cmp     word [bx+E_Y], 224      ; fell below the map: remove
        jge     .remove
        cmp     byte [bx+E_STATE], S_WAIT
        jne     .active
        mov     ax, [camera_x]
        add     ax, SCREEN_W+16         ; one tile outside the screen
        cmp     [bx+E_X], ax
        jge     .done
        mov     byte [bx+E_STATE], S_WALK
        jmp     .done
.active:
        cmp     byte [bx+E_GRACE], 0
        je      .nograce
        dec     byte [bx+E_GRACE]
.nograce:
        cmp     byte [bx+E_STATE], S_FLAT
        jne     .moving
        dec     byte [bx+E_TIMER]       ; flat Goomba: wait, then vanish
        jnz     .done
        jmp     .remove
.moving:
        push    bx
        call    EnemyFall
        cmp     ax, 0
        jne     .done                   ; still falling this frame
        cmp     byte [bx+E_STATE], S_SHELL
        je      .done                   ; a stationary shell does not walk
        push    bx
        call    EnemyWalk
        cmp     byte [bx+E_STATE], S_SLIDE
        jne     .done
        push    bx
        call    ShellKills
        jmp     .done
.remove:
        mov     byte [bx+E_TYPE], T_NONE
.done:
        popa
        pop     bp
        ret     2

; ----------------------------------------------------------------------
;  Name              : EnemyFall
;  Purpose           : Drops an entity by 2 pixels if there is no solid
;                      floor directly beneath its horizontal center.
;  Inputs            : [BP+4] = pointer to 16-byte entity record.
;  Outputs           : AX = 1 if entity fell 2 pixels, else AX = 0.
;  Registers Changed : AX (cleans 2 bytes from stack).
; ----------------------------------------------------------------------
EnemyFall:
        push    bp
        mov     bp, sp
        push    bx
        mov     bx, [bp+4]
        mov     ax, [bx+E_X]
        add     ax, 8
        push    ax
        push    word [bx+E_Y]
        call    IsSolid
        cmp     ax, 0
        jne     .ground
        add     word [bx+E_Y], 2
        mov     ax, 1
        jmp     .out
.ground:
        xor     ax, ax
.out:
        pop     bx
        pop     bp
        ret     2

; ----------------------------------------------------------------------
;  Name              : EnemyWalk
;  Purpose           : Moves an entity horizontally using 8.8 speed
;                      accumulation and reverses direction at walls,
;                      ledges (walking Koopas), or other walking enemies.
;  Inputs            : [BP+4] = pointer to 16-byte entity record.
;  Outputs           : Updates [E_X], [E_ACC], and [E_DIR].
;  Registers Changed : None (cleans 2 bytes from stack).
; ----------------------------------------------------------------------
EnemyWalk:
        push    bp
        mov     bp, sp
        pusha
        mov     bx, [bp+4]
        mov     ax, GOOMBA_SPEED
        cmp     byte [bx+E_TYPE], T_KOOPA
        jne     .notkoopa
        mov     ax, KOOPA_SPEED
        cmp     byte [bx+E_STATE], S_SLIDE
        jne     .speedok
        mov     ax, SHELL_SPEED
        jmp     .speedok
.notkoopa:
        cmp     byte [bx+E_TYPE], T_MUSH
        jne     .speedok
        mov     ax, MUSH_SPEED
.speedok:
        add     [bx+E_ACC], al          ; fraction part
        mov     al, ah                  ; whole pixels
        mov     ah, 0
        adc     al, 0                   ; plus the carry from the fraction
        mov     cx, ax                  ; pixels to move this frame
.step:
        cmp     cx, 0
        je      .done
        mov     dx, [bx+E_X]
        cmp     byte [bx+E_DIR], 0
        jl      .goingleft
        inc     dx
        mov     si, dx
        add     si, 15                  ; probe the right edge
        jmp     .probe
.goingleft:
        dec     dx
        mov     si, dx                  ; probe the left edge
.probe:
        mov     ax, [bx+E_Y]
        sub     ax, 8
        push    si
        push    ax
        call    IsSolid
        cmp     ax, 0
        jne     .turn                   ; wall ahead
        cmp     byte [bx+E_TYPE], T_KOOPA
        jne     .move
        cmp     byte [bx+E_STATE], S_WALK
        jne     .move
        push    si                      ; walking Koopa: floor ahead?
        push    word [bx+E_Y]
        call    IsSolid
        cmp     ax, 0
        je      .turn
.move:
        mov     [bx+E_X], dx
        cmp     byte [bx+E_TYPE], T_MUSH
        je      .next
        cmp     byte [bx+E_STATE], S_WALK
        jne     .next
        push    bx
        push    word MASK_WALKERS
        call    FindOverlap
        cmp     ax, 0
        je      .next
        neg     byte [bx+E_DIR]         ; bumped into another enemy: turn
        mov     al, [bx+E_DIR]
        cbw
        add     [bx+E_X], ax            ; and step back out of it
        jmp     .done
.next:
        dec     cx
        jmp     .step
.turn:
        neg     byte [bx+E_DIR]
.done:
        popa
        pop     bp
        ret     2

; ----------------------------------------------------------------------
;  Name              : FindOverlap
;  Purpose           : Finds another Goomba or Koopa matching a state
;                      bitmask within 12 pixels of the given entity.
;  Inputs            : [BP+6] = pointer to source entity record,
;                      [BP+4] = state bitmask (MASK_WALKERS / MASK_KILLABLE).
;  Outputs           : AX = pointer to overlapping enemy record, or 0.
;  Registers Changed : AX (cleans 4 bytes from stack).
; ----------------------------------------------------------------------
FindOverlap:
        push    bp
        mov     bp, sp
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        mov     si, enemies
        mov     di, MAX_ENT
.loop:
        cmp     si, [bp+6]
        je      .skip                   ; never itself
        mov     al, [si+E_TYPE]
        cmp     al, T_GOOMBA
        je      .typeok
        cmp     al, T_KOOPA
        jne     .skip
.typeok:
        mov     cl, [si+E_STATE]
        mov     dx, 1
        shl     dx, cl                  ; bit for this state
        test    dx, [bp+4]
        jz      .skip
        mov     bx, [bp+6]
        mov     ax, [si+E_X]
        sub     ax, [bx+E_X]
        jge     .xpos
        neg     ax
.xpos:
        cmp     ax, 12
        jge     .skip
        mov     ax, [si+E_Y]
        sub     ax, [bx+E_Y]
        jge     .ypos
        neg     ax
.ypos:
        cmp     ax, 12
        jge     .skip
        mov     ax, si                  ; found one
        jmp     .out
.skip:
        add     si, E_SIZE
        dec     di
        jnz     .loop
        xor     ax, ax
.out:
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     bp
        ret     4

; ----------------------------------------------------------------------
;  Name              : ShellKills
;  Purpose           : Defeats all vulnerable enemies touched by a sliding
;                      Koopa shell and awards +500 points per kill.
;  Inputs            : [BP+4] = pointer to sliding shell record.
;  Outputs           : Sets defeated enemies' E_TYPE = T_NONE and adds 500 pts.
;  Registers Changed : None (cleans 2 bytes from stack).
; ----------------------------------------------------------------------
ShellKills:
        push    bp
        mov     bp, sp
        push    ax
        push    bx
.again:
        push    word [bp+4]
        push    word MASK_KILLABLE
        call    FindOverlap
        cmp     ax, 0
        je      .out
        mov     bx, ax
        mov     byte [bx+E_TYPE], T_NONE
        push    word 500
        call    AddScore
        jmp     .again
.out:
        pop     bx
        pop     ax
        pop     bp
        ret     2

; ======================================================================
;  Mario against enemies (step 5)
; ======================================================================

; ----------------------------------------------------------------------
;  Name              : ResolveMario
;  Purpose           : Tests Mario's hitbox against every active, non-
;                      flattened entity record during ST_PLAY.
;  Inputs            : [enemies] table, Mario state variables.
;  Outputs           : Calls ResolveOne for each eligible entity.
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
ResolveMario:
        pusha
        mov     si, enemies
        mov     cx, MAX_ENT
.next:
        cmp     byte [si+E_TYPE], T_NONE
        je      .skip
        cmp     byte [si+E_STATE], S_WAIT
        je      .skip
        cmp     byte [si+E_STATE], S_FLAT
        je      .skip
        push    si
        call    ResolveOne
.skip:
        add     si, E_SIZE
        dec     cx
        jnz     .next
        popa
        ret

; ----------------------------------------------------------------------
;  Name              : ResolveOne
;  Purpose           : Resolves Mario's collision with one entity: stomp,
;                      damage to Mario, shell kick (+400), or mushroom (+1000).
;  Inputs            : [BP+4] = pointer to 16-byte entity record.
;  Outputs           : Updates entity state, Mario health/velocity, and score.
;  Registers Changed : None (cleans 2 bytes from stack).
; ----------------------------------------------------------------------
ResolveOne:
        push    bp
        mov     bp, sp
        pusha
        mov     bx, [bp+4]
        cmp     word [game_state], ST_PLAY
        je      .continue               ; process enemy only while playing
        jmp     .done                   ; Mario already dying
.continue:
        call    MarioHeight
        mov     si, ax
        mov     dx, [mario_y]
        sub     dx, si                  ; top of Mario
        mov     ax, [mario_x]
        add     ax, 2
        push    ax                      ; Mario box: x+2, top, 12, height
        push    dx
        push    word 12
        push    si
        mov     ax, [bx+E_X]
        add     ax, 2
        push    ax                      ; enemy box: x+2, y-16, 12, 16
        mov     ax, [bx+E_Y]
        sub     ax, 16
        push    ax
        push    word 12
        push    word 16
        call    RectOverlap
        cmp     ax, 0
        je      .done
        cmp     byte [bx+E_TYPE], T_MUSH
        je      .mushroom
        cmp     byte [bx+E_STATE], S_SHELL
        je      .shell
        cmp     byte [bx+E_STATE], S_SLIDE
        jne     .walker
        cmp     byte [bx+E_GRACE], 0
        jne     .done                   ; a freshly kicked shell ignores Mario
.walker:
        cmp     word [mario_vy], 0
        jle     .hurt                   ; not moving down: no stomp
        mov     ax, [bx+E_Y]
        sub     ax, 8                   ; middle of the enemy
        cmp     [mario_prev_y], ax
        jg      .hurt                   ; feet were not above the upper half
        push    bx
        call    StompEnemy
        jmp     .done
.hurt:
        call    HurtMario
        jmp     .done
.shell:
        cmp     byte [bx+E_GRACE], 0
        jne     .done
        push    word 400                ; kick a stationary shell
        call    AddScore
        mov     byte [bx+E_STATE], S_SLIDE
        mov     byte [bx+E_GRACE], KICK_GRACE
        mov     byte [bx+E_DIR], 1      ; slide away from Mario
        mov     ax, [mario_x]
        mov     dx, [bx+E_X]
        cmp     ax, dx
        jl      .done
        mov     byte [bx+E_DIR], 0FFh
        jmp     .done
.mushroom:
        push    word 1000
        call    AddScore
        cmp     byte [hp], 2
        jae     .gone                   ; already Super: points only
        push    word 2
        call    SetHealth               ; feet stay where they are
.gone:
        mov     byte [bx+E_TYPE], T_NONE
.done:
        popa
        pop     bp
        ret     2

; ----------------------------------------------------------------------
;  Name              : StompEnemy
;  Purpose           : Awards stomp-chain points, bounces Mario upward,
;                      and flattens a Goomba or shells a Koopa.
;  Inputs            : [BP+4] = pointer to stomped enemy record.
;  Outputs           : Updates [mario_vy], [stomp_chain], and enemy state.
;  Registers Changed : None (cleans 2 bytes from stack).
; ----------------------------------------------------------------------
StompEnemy:
        push    bp
        mov     bp, sp
        pusha
        mov     bx, [bp+4]
        call    AddChainPoints
        mov     word [mario_vy], STOMP_BOUNCE
        cmp     byte [keys+KEY_SPACE], 0
        je      .bounce
        mov     word [mario_vy], STOMP_BOUNCE_HI
.bounce:
        mov     byte [jump_active], 0
        mov     byte [on_ground], 0
        cmp     byte [bx+E_TYPE], T_GOOMBA
        jne     .koopa
        mov     byte [bx+E_STATE], S_FLAT
        mov     byte [bx+E_TIMER], FLAT_FRAMES
        jmp     .done
.koopa:
        mov     byte [bx+E_STATE], S_SHELL
        mov     byte [bx+E_GRACE], KICK_GRACE
.done:
        popa
        pop     bp
        ret     2

; ----------------------------------------------------------------------
;  Name              : AddChainPoints
;  Purpose           : Awards escalating stomp-chain points (100..8000)
;                      and grants a 1-UP on the 11th consecutive stomp.
;  Inputs            : [stomp_chain], [chain_pts].
;  Outputs           : Updates score or [lives], and increments [stomp_chain].
;  Registers Changed : None.
; ----------------------------------------------------------------------
AddChainPoints:
        push    ax
        push    bx
        mov     bx, [stomp_chain]
        cmp     bx, 10
        jae     .oneup
        shl     bx, 1
        push    word [chain_pts+bx]
        call    AddScore
        inc     word [stomp_chain]
        jmp     .out
.oneup:
        call    GiveLife
.out:
        pop     bx
        pop     ax
        ret

; ----------------------------------------------------------------------
;  Name              : HurtMario
;  Purpose           : Applies enemy damage if [invuln] == 0: shrinks Super
;                      Mario to Small with 2-s blink, or kills Small Mario.
;  Inputs            : [invuln], [hp].
;  Outputs           : Sets HP = 1 and [invuln] = 54, or calls StartDying(0).
;  Registers Changed : None.
; ----------------------------------------------------------------------
HurtMario:
        push    ax
        cmp     word [invuln], 0
        jne     .out
        cmp     byte [hp], 2
        jb      .die
        push    word 1
        call    SetHealth
        mov     word [invuln], INVULN_FRAMES
        jmp     .out
.die:
        push    word 0
        call    StartDying
.out:
        pop     ax
        ret
