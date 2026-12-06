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

; ----------------------------------------------------------------------
;  Name              : StartDying
;  Purpose           : Transitions to ST_DYING, starts death timer, and
;                      applies a 48-px hop unless falling into a pit.
;  Inputs            : [BP+4] = death kind (0 = enemy/timeout hop, 1 = pit).
;  Outputs           : Sets [game_state] = ST_DYING, [dying_timer] = 40,
;                      [mario_vx] = 0, and [mario_vy].
;  Registers Changed : None (cleans 2 bytes from stack).
; ----------------------------------------------------------------------
StartDying:
        push    bp
        mov     bp, sp
        push    ax
        mov     word [game_state], ST_DYING
        mov     word [dying_timer], DEATH_FRAMES
        mov     word [mario_vx], 0
        mov     word [mario_vy], 0
        cmp     word [bp+4], 0
        jne     .pit
        mov     word [mario_vy], DEATH_HOP
.pit:
        mov     word [invuln], 0
        pop     ax
        pop     bp
        ret     2

; ----------------------------------------------------------------------
;  Name              : UpdateClock
;  Purpose           : Decrements [time_left] once per second (273 tenths
;                      of a tick) and ticks down [invuln] blink timer.
;  Inputs            : [tick_elapsed], [clock_acc], [time_left], [invuln].
;  Outputs           : Updates [clock_acc], [time_left], and [invuln].
;  Registers Changed : None.
; ----------------------------------------------------------------------
UpdateClock:
        push    ax
        push    dx
        mov     ax, [tick_elapsed]
        cmp     ax, 4
        jbe     .ok
        mov     ax, 4
.ok:
        mov     dx, 10
        mul     dx
        add     [clock_acc], ax
        cmp     word [clock_acc], 273
        jb      .inv
        sub     word [clock_acc], 273
        dec     word [time_left]
.inv:
        cmp     word [invuln], 0
        je      .out
        dec     word [invuln]
.out:
        pop     dx
        pop     ax
        ret

; ----------------------------------------------------------------------
;  Name              : CheckEnd
;  Purpose           : Step 7 of gameplay frame; checks pit death (top >= 192),
;                      timer expiration (time_left <= 0), or flagpole hit.
;  Inputs            : [mario_y], [form], [time_left], [flag_hit].
;  Outputs           : Calls StartDying or StartWin if triggered.
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
CheckEnd:
        pusha
        call    MarioHeight
        mov     bx, [mario_y]
        sub     bx, ax                  ; top of Mario
        cmp     bx, 192                 ; below the bottom of the map
        jl      .time
        push    word 1
        call    StartDying
        jmp     .out
.time:
        cmp     word [time_left], 0
        jg      .flag
        push    word 0
        call    StartDying
        jmp     .out
.flag:
        cmp     byte [flag_hit], 0
        je      .out
        call    StartWin
.out:
        popa
        ret

; ----------------------------------------------------------------------
;  Name              : StartWin
;  Purpose           : Transitions to ST_WIN, awards flagpole height-zone
;                      points (100..5000), snaps Mario to the pole, and
;                      saves remaining clock time.
;  Inputs            : [mario_y], [flag_col], [time_left].
;  Outputs           : Sets [game_state] = ST_WIN, updates score, snaps
;                      [mario_x], and stores [time_saved].
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
StartWin:
        pusha
        mov     word [game_state], ST_WIN
        mov     ax, [mario_y]
        dec     ax
        shr     ax, 4                   ; map row of Mario's feet
        mov     bx, 5000
        cmp     ax, 3
        jbe     .award
        mov     bx, 2000
        cmp     ax, 4
        je      .award
        mov     bx, 800
        cmp     ax, 5
        je      .award
        mov     bx, 400
        cmp     ax, 7
        jbe     .award
        mov     bx, 100
.award:
        push    bx
        call    AddScore
        mov     ax, [flag_col]
        shl     ax, 4
        mov     [mario_x], ax
        mov     word [mario_vx], 0
        mov     word [mario_vy], 0
        mov     byte [on_ground], 0
        mov     word [win_timer], 0
        mov     byte [win_phase], 0
        mov     ax, [time_left]
        mov     [time_saved], ax
        call    FlushHits
        popa
        ret

; ----------------------------------------------------------------------
;  Name              : UpdateCamera
;  Purpose           : Advances [camera_x] forward when Mario passes screen
;                      midpoint X = 160, clamps to [0, 640], prevents
;                      backward scrolling, and blocks Mario at left edge.
;  Inputs            : [mario_x], [camera_x].
;  Outputs           : Updates [camera_x] and clamps [mario_x].
;  Registers Changed : None.
; ----------------------------------------------------------------------
UpdateCamera:
        push    ax
        mov     ax, [mario_x]
        cmp     ax, 944                 ; right end of the level
        jle     .rightok
        mov     ax, 944
        mov     [mario_x], ax
        mov     word [mario_vx], 0
.rightok:
        sub     ax, [camera_x]          ; screen x
        cmp     ax, 160
        jle     .leftwall
        mov     ax, [mario_x]
        sub     ax, 160                 ; camera that keeps Mario at 160
        cmp     ax, MAX_CAM
        jle     .limited
        mov     ax, MAX_CAM
.limited:
        cmp     ax, [camera_x]
        jle     .leftwall               ; never decrease
        mov     [camera_x], ax
.leftwall:
        mov     ax, [mario_x]
        cmp     ax, [camera_x]
        jge     .out
        mov     ax, [camera_x]
        mov     [mario_x], ax           ; invisible wall on the left edge
        mov     word [mario_vx], 0
        mov     byte [mario_xf], 0
.out:
        pop     ax
        ret

; ----------------------------------------------------------------------
;  Name              : DebugKeys
;  Purpose           : Handles documented live-demo debug hotkeys:
;                      F1 (time = 5), F2 (coins = 99), F3 (Super Mario).
;  Inputs            : [keyhit+KEY_F1..KEY_F3].
;  Outputs           : Updates [time_left], [coins], or [hp]/[form].
;  Registers Changed : None.
; ----------------------------------------------------------------------
DebugKeys:
        push    ax
        push    word KEY_F1
        call    ConsumeKey
        cmp     al, 0
        je      .f2
        mov     word [time_left], 5
.f2:
        push    word KEY_F2
        call    ConsumeKey
        cmp     al, 0
        je      .f3
        mov     word [coins], 99
.f3:
        push    word KEY_F3
        call    ConsumeKey
        cmp     al, 0
        je      .out
        push    word 2
        call    SetHealth
.out:
        pop     ax
        ret

; ======================================================================
;  Reset routines (Module 15)
; ======================================================================

; ----------------------------------------------------------------------
;  Name              : ResetLevel 
;  Purpose           : Restores [map_work] from [map_orig], resets [enemies] 
;                      from [enemy_init], and resets hero position, HP, 
;                      camera, and 300-s clock (preserving score/coins/lives). 
;  Inputs            : [map_orig], [enemy_init]. 
;  Outputs           : Re-initializes level map, entities, hero, and clock. 
;  Registers Changed : None (PUSHA/POPA, ES preserved). 
; ----------------------------------------------------------------------
ResetLevel:
        pusha
        push    es
        mov     ax, ds
        mov     es, ax
        cld
        mov     si, map_orig            ; restore the map with one block move
        mov     di, map_work
        mov     cx, MAP_SIZE/2
        rep     movsw
        mov     si, enemy_init          ; and all enemy records
        mov     di, enemies
        mov     cx, (MAX_ENT*E_SIZE)/2
        rep     movsw
        mov     word [mario_x], 32
        mov     byte [mario_xf], 0
        mov     word [mario_y], 160
        mov     byte [mario_yf], 0
        mov     word [mario_vx], 0
        mov     word [mario_vy], 0
        mov     word [mario_prev_y], 160
        mov     byte [on_ground], 1
        mov     byte [facing], 0
        mov     byte [jump_prev], 0
        mov     byte [jump_active], 0
        mov     byte [hp], 1
        mov     byte [form], 0
        mov     word [invuln], 0
        mov     word [stomp_chain], 0
        mov     byte [flag_hit], 0
        mov     byte [mario_hidden], 0
        mov     word [camera_x], 0
        mov     word [time_left], 300
        mov     word [clock_acc], 0
        mov     word [frame_cnt], 0
        pop     es
        popa
        ret

; ----------------------------------------------------------------------
;  Name              : NewGame
;  Purpose           : Starts a brand-new game by zeroing score and coins,
;                      setting lives = 3, resetting the level, and entering
;                      ST_PLAY.
;  Inputs            : None.
;  Outputs           : Resets session stats, calls ResetLevel, sets ST_PLAY.
;  Registers Changed : AX (via FlushHits).
; ----------------------------------------------------------------------
NewGame:
        mov     word [score_lo], 0
        mov     word [score_hi], 0
        mov     word [coins], 0
        mov     word [lives], 3
        call    ResetLevel
        mov     word [game_state], ST_PLAY
        call    FlushHits
        ret

; ======================================================================
;  Drawing the game world (step 9 of the frame)
; ======================================================================

; ----------------------------------------------------------------------
;  Name              : DrawEntities
;  Purpose           : Renders all active, on-screen Goombas, Koopas,
;                      shells, and mushrooms into the off-screen buffer.
;  Inputs            : [enemies], [camera_x], [frame_cnt].
;  Outputs           : Blits visible entity sprites into [fb_seg].
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
DrawEntities:
        pusha
        mov     si, enemies
        mov     cx, MAX_ENT
.next:
        cmp     byte [si+E_TYPE], T_NONE
        je      .skip
        cmp     byte [si+E_STATE], S_WAIT
        je      .skip
        mov     di, [si+E_X]
        sub     di, [camera_x]          ; screen x = world x - camera x
        cmp     di, -16
        jle     .skip
        cmp     di, SCREEN_W
        jge     .skip
        xor     dx, dx                  ; flags
        mov     al, [si+E_TYPE]
        cmp     al, T_GOOMBA
        je      .goomba
        cmp     al, T_MUSH
        je      .mush
        mov     bx, gfx_koopa           ; Koopa (art faces left)
        cmp     byte [si+E_STATE], S_SHELL
        jb      .koopadir
        mov     bx, gfx_shell
        jmp     .draw
.koopadir:
        cmp     byte [si+E_DIR], 0
        jl      .draw
        mov     dx, FLAG_MIRROR
        jmp     .draw
.goomba:
        mov     bx, gfx_goomba_flat
        cmp     byte [si+E_STATE], S_FLAT
        je      .draw
        mov     bx, gfx_goomba
        test    word [frame_cnt], 4     ; mirror every few frames = walking
        jz      .draw
        mov     dx, FLAG_MIRROR
        jmp     .draw
.mush:
        mov     bx, gfx_mushroom
.draw:
        mov     ax, [si+E_Y]
        sub     ax, 16                  ; feet -> top of the sprite
        push    di
        push    ax
        push    bx
        push    dx
        call    DrawSprite
.skip:
        add     si, E_SIZE
        dec     cx
        jnz     .next
        popa
        ret

; ----------------------------------------------------------------------
;  Name              : DrawMario
;  Purpose           : Renders Small (16x16) or Super (16x32) Mario in his
;                      current pose, mirrored when facing left and blinking
;                      on alternate frames while [invuln] > 0.
;  Inputs            : [mario_x], [mario_y], [camera_x], [form], [facing],
;                      [on_ground], [mario_vx], [invuln], [mario_hidden].
;  Outputs           : Draws Mario sprite(s) into [fb_seg].
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
DrawMario:
        pusha
        cmp     byte [mario_hidden], 0
        je      .chk_invuln             ; not hidden -> check invulnerability
        jmp     .done
.chk_invuln:
        cmp     word [invuln], 0
        je      .visible
        test    word [invuln], 2        ; draw only on alternate frames
        jz      .visible
        jmp     .done
.visible:
        xor     dx, dx
        cmp     byte [facing], 0
        je      .noflip
        mov     dx, FLAG_MIRROR
.noflip:
        xor     bx, bx                  ; pose 0 = stand
        cmp     word [game_state], ST_DYING
        je      .jump
        cmp     byte [on_ground], 0
        je      .jump
        cmp     word [mario_vx], 0
        je      .pose
        test    word [frame_cnt], 4     ; alternate stand / run while moving
        jz      .pose
        mov     bx, 2                   ; pose 1 = run
        jmp     .pose
.jump:
        mov     bx, 4                   ; pose 2 = jump
.pose:
        mov     si, [mario_x]
        sub     si, [camera_x]
        mov     di, [mario_y]
        cmp     byte [form], 1
        je      .super
        sub     di, 16                  ; small: one 16x16 sprite
        push    si
        push    di
        push    word [small_pose+bx]
        push    dx
        call    DrawSprite
        jmp     .done
.super:
        sub     di, 32                  ; super: head part + body part
        push    si
        push    di
        push    word gfx_super_top
        push    dx
        call    DrawSprite
        add     di, 16
        push    si
        push    di
        push    word [super_pose+bx]
        push    dx
        call    DrawSprite
.done:
        popa
        ret

; ----------------------------------------------------------------------
;  Name              : DrawHUD
;  Purpose           : Renders the top 16-pixel black HUD strip displaying
;                      SCORE, COINS, WORLD 1-1, TIME, LIVES, and 2 hearts.
;  Inputs            : [score_lo], [score_hi], [coins], [time_left],
;                      [lives], [hp].
;  Outputs           : Draws all HUD labels, numbers, and heart icons.
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
DrawHUD:
        pusha
        FILLRECT 0, 0, SCREEN_W, 16, 0
        PRINT   4,   0, s_score,  14, 1
        PRINT   68,  0, s_coins,  14, 1
        PRINT   124, 0, s_world,  14, 1
        PRINT   180, 0, s_time,   14, 1
        PRINT   228, 0, s_lives,  14, 1
        PRINT   272, 0, s_health, 14, 1
        NUMBER  [score_lo], [score_hi], 6, numbuf
        PRINT   4, 8, numbuf, 15, 1
        mov     byte [numbuf], 'x'
        NUMBER  [coins], 0, 2, numbuf+1
        PRINT   68, 8, numbuf, 15, 1
        PRINT   124, 8, s_worldval, 15, 1
        NUMBER  [time_left], 0, 3, numbuf
        PRINT   180, 8, numbuf, 15, 1
        mov     byte [numbuf], 'x'
        NUMBER  [lives], 0, 2, numbuf+1
        PRINT   228, 8, numbuf, 15, 1
        mov     ax, 8                   ; hearts: filled red / empty grey
        cmp     byte [hp], 1
        jb      .h1
        mov     ax, 12
.h1:
        push    word 276
        push    word 8
        push    word 3                  ; heart shape of the BIOS font
        push    ax
        push    word 1
        call    DrawChar
        mov     ax, 8
        cmp     byte [hp], 2
        jb      .h2
        mov     ax, 12
.h2:
        push    word 290
        push    word 8
        push    word 3
        push    ax
        push    word 1
        call    DrawChar
        popa
        ret

; ----------------------------------------------------------------------
;  Name              : DrawGameFrame
;  Purpose           : Step 9 of gameplay frame; renders sky clear, map,
;                      entities, Mario, top HUD bar, and bottom border bar.
;  Inputs            : All active world, entity, and player state variables.
;  Outputs           : Composes complete 320x200 frame in [fb_seg].
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
DrawGameFrame:
        pusha
        call    ClearFrame
        call    DrawMap
        call    DrawEntities
        call    DrawMario
        call    DrawHUD
        FILLRECT 0, 192, SCREEN_W, 8, 0
        popa
        ret

; ======================================================================
;  MODULE 14 : screens
; ======================================================================

; ----------------------------------------------------------------------
;  Name              : DrawTitle
;  Purpose           : Renders the Title Screen with brick border, ground,
;                      Mario/Goomba art, title banner, menu box, and credits.
;  Inputs            : [menu_sel].
;  Outputs           : Draws complete title screen into [fb_seg].
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
DrawTitle:
        pusha
        call    ClearFrame
        xor     bx, bx
.hor:
        mov     ax, bx
        shl     ax, 4
        push    word TILE_BRICK
        push    ax
        push    word 0
        call    DrawTile
        push    word TILE_BRICK
        push    ax
        push    word 176
        call    DrawTile
        inc     bx
        cmp     bx, 20
        jb      .hor
        mov     bx, 1
.ver:
        mov     ax, bx
        shl     ax, 4
        push    word TILE_BRICK
        push    word 0
        push    ax
        call    DrawTile
        push    word TILE_BRICK
        push    word 304
        push    ax
        call    DrawTile
        inc     bx
        cmp     bx, 11
        jb      .ver
        mov     bx, 1
.ground:
        mov     ax, bx
        shl     ax, 4
        push    word TILE_GROUND
        push    ax
        push    word 160
        call    DrawTile
        inc     bx
        cmp     bx, 19
        jb      .ground
        push    word 24
        push    word 144
        push    word gfx_mario_stand
        push    word 0
        call    DrawSprite
        push    word 272
        push    word 144
        push    word gfx_goomba
        push    word 0
        call    DrawSprite
        PRINTC  28, s_title1, 12, 3
        PRINTC  62, s_title2, 15, 2
        BOX     104, 88, 112, 52, 15, 0
        mov     ax, 14                  ; highlighted line is yellow
        mov     dx, 15
        mov     cx, 98                  ; y of the arrow
        cmp     byte [menu_sel], 0
        je      .colours
        mov     ax, 15
        mov     dx, 14
        mov     cx, 118
.colours:
        push    word 132
        push    word 98
        push    word s_start
        push    ax
        push    word 1
        call    DrawText
        push    word 132
        push    word 118
        push    word s_exit
        push    dx
        push    word 1
        call    DrawText
        push    word 116
        push    cx
        push    word '>'
        push    word 14
        push    word 1
        call    DrawChar
        PRINTC  164, s_team, 15, 1
        popa
        ret

; ----------------------------------------------------------------------
;  Name              : DrawPauseOverlay
;  Purpose           : Draws the centered PAUSED dialog box on top of the
;                      frozen gameplay frame.
;  Inputs            : None.
;  Outputs           : Renders pause box and resume instructions in [fb_seg].
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
DrawPauseOverlay:
        pusha
        BOX     80, 60, 160, 56, 15, 0
        PRINTC  68, s_paused, 14, 2
        PRINTC  94, s_resume, 15, 1
        popa
        ret

; ----------------------------------------------------------------------
;  Name              : DrawLifeLost
;  Purpose           : Renders the black WORLD 1-1 life-lost screen with
;                      Mario's sprite and remaining life count.
;  Inputs            : [lives].
;  Outputs           : Draws life-lost screen into [fb_seg].
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
DrawLifeLost:
        pusha
        FILLRECT 0, 0, SCREEN_W, SCREEN_H, 0
        PRINTC  36, s_worldbig, 15, 3
        push    word 96
        push    word 98
        push    word gfx_mario_stand
        push    word 0
        call    DrawSprite
        mov     byte [numbuf], 'x'
        mov     byte [numbuf+1], ' '
        NUMBER  [lives], 0, 1, numbuf+2
        PRINT   140, 96, numbuf, 15, 3
        PRINTC  150, s_liveslft, 14, 2
        popa
        ret

; ----------------------------------------------------------------------
;  Name              : DrawGameOver
;  Purpose           : Renders the red-bordered Game Over screen displaying
;                      final score, coins, time left, and return prompt.
;  Inputs            : [score_lo], [score_hi], [coins], [time_left].
;  Outputs           : Draws Game Over screen into [fb_seg].
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
DrawGameOver:
        pusha
        FILLRECT 0, 0, SCREEN_W, SCREEN_H, 0
        BOX     40, 30, 240, 140, 4, 0
        PRINTC  58, s_gameover, 12, 3
        PRINT   72, 104, s_final, 15, 1
        NUMBER  [score_lo], [score_hi], 6, numbuf
        PRINT   176, 104, numbuf, 15, 1
        PRINT   72, 124, s_coinslab, 14, 1
        NUMBER  [coins], 0, 2, numbuf
        PRINT   128, 124, numbuf, 14, 1
        PRINT   168, 124, s_timelab, 14, 1
        NUMBER  [time_left], 0, 3, numbuf
        PRINT   216, 124, numbuf, 14, 1
        PRINTC  148, s_entertitle, 10, 1
        popa
        ret

; ----------------------------------------------------------------------
;  Name              : DrawComplete
;  Purpose           : Renders the Level Complete summary box displaying
;                      base score, coins, time left x 50 bonus, and final score.
;  Inputs            : [score_before_lo/hi], [coins], [time_saved],
;                      [bonus_val], [score_lo/hi].
;  Outputs           : Draws Level Complete screen into [fb_seg].
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
DrawComplete:
        pusha
        FILLRECT 0, 0, SCREEN_W, SCREEN_H, 0
        BOX     30, 20, 260, 160, 14, 1
        PRINTC  34, s_lvlcomp, 14, 2
        PRINT   56, 72, s_score2, 15, 1
        NUMBER  [score_before_lo], [score_before_hi], 6, numbuf
        PRINT   176, 72, numbuf, 15, 1
        PRINT   56, 88, s_coins2, 15, 1
        mov     byte [numbuf], 'x'
        NUMBER  [coins], 0, 2, numbuf+1
        PRINT   176, 88, numbuf, 15, 1
        PRINT   56, 104, s_timeleft, 15, 1
        NUMBER  [time_saved], 0, 3, numbuf
        PRINT   176, 104, numbuf, 15, 1
        PRINT   212, 104, s_x50, 15, 1
        PRINT   56, 120, s_timebonus, 15, 1
        mov     byte [numbuf], '+'
        NUMBER  [bonus_val], 0, 5, numbuf+1
        PRINT   176, 120, numbuf, 15, 1
        PRINT   56, 136, s_finalscore, 14, 1
        NUMBER  [score_lo], [score_hi], 6, numbuf
        PRINT   176, 136, numbuf, 15, 1
        PRINTC  158, s_cont, 10, 1
        popa
        ret

; ======================================================================
;  State handlers - one call = one frame  (jump table state_table)
; ======================================================================

; ----------------------------------------------------------------------
;  Name              : StateNone
;  Purpose           : No-op state handler entry for ST_EXIT in state_table.
;  Inputs            : None.
;  Outputs           : None.
;  Registers Changed : None.
; ----------------------------------------------------------------------
StateNone:
        ret

; ----------------------------------------------------------------------
;  Name              : StateTitle
;  Purpose           : Updates Title Screen menu selection (Up/Down),
;                      launches NewGame on Enter, exits on Esc, and renders.
;  Inputs            : [keyhit], [menu_sel].
;  Outputs           : Updates [menu_sel], [game_state], and screen buffer.
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
StateTitle:
        pusha
        push    word KEY_UP
        call    ConsumeKey
        cmp     al, 0
        je      .noup
        mov     byte [menu_sel], 0
.noup:
        push    word KEY_DOWN
        call    ConsumeKey
        cmp     al, 0
        je      .nodown
        mov     byte [menu_sel], 1
.nodown:
        push    word KEY_ESC
        call    ConsumeKey
        cmp     al, 0
        jne     .exit
        push    word KEY_ENTER
        call    ConsumeKey
        cmp     al, 0
        je      .draw
        cmp     byte [menu_sel], 0
        jne     .exit
        call    NewGame                 ; START GAME
        jmp     .out
.exit:
        mov     word [game_state], ST_EXIT
        jmp     .out
.draw:
        call    DrawTitle
        call    FlipScreen
.out:
        popa
        ret

; ----------------------------------------------------------------------
;  Name              : StatePlaying
;  Purpose           : Executes the 10-step per-frame active gameplay loop
;                      (Pause/Esc, debug keys, physics, enemies, collisions,
;                      clock, end checks, camera, render, and flip).
;  Inputs            : Active game state and input tables.
;  Outputs           : Advances world simulation by one frame and flips screen.
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
StatePlaying:
        pusha
        push    word KEY_P
        call    ConsumeKey
        cmp     al, 0
        je      .noP
        mov     word [game_state], ST_PAUSE
        call    DrawPauseOverlay        ; the last picture stays visible
        call    FlipScreen
        jmp     .out
.noP:
        push    word KEY_ESC
        call    ConsumeKey
        cmp     al, 0
        je      .play
        mov     word [game_state], ST_TITLE
        call    FlushHits
        jmp     .out
.play:
        call    DebugKeys
        inc     word [frame_cnt]
        call    UpdateMario             ; 3
        call    UpdateEnemies           ; 4
        call    MarioTouchTiles         ; 5 coins and flag pole
        call    ResolveMario            ; 5 stomp, damage, kick, collect
        call    UpdateClock             ; 6
        call    CheckEnd                ; 7
        call    UpdateCamera            ; 8
        call    DrawGameFrame           ; 9
        call    FlipScreen              ; 10
.out:
        popa
        ret

; ----------------------------------------------------------------------
;  Name              : StatePaused
;  Purpose           : Freezes gameplay while paused; resumes on P or
;                      returns to the Title Screen on Esc.
;  Inputs            : [keyhit+KEY_P], [keyhit+KEY_ESC].
;  Outputs           : Updates [game_state] to ST_PLAY or ST_TITLE.
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
StatePaused:
        pusha
        push    word KEY_P
        call    ConsumeKey
        cmp     al, 0
        je      .noP
        mov     word [game_state], ST_PLAY
        jmp     .out
.noP:
        push    word KEY_ESC
        call    ConsumeKey
        cmp     al, 0
        je      .out
        mov     word [game_state], ST_TITLE
        call    FlushHits
.out:
        popa
        ret

; ----------------------------------------------------------------------
;  Name              : StateDying
;  Purpose           : Animates Mario's death fall without collisions until
;                      [dying_timer] reaches 0, then decrements lives and
;                      transitions to ST_LIFELOST or ST_GAMEOVER.
;  Inputs            : [mario_vy], [dying_timer], [lives].
;  Outputs           : Updates [mario_y], [lives], and [game_state].
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
StateDying:
        pusha
        mov     ax, [mario_vy]
        add     ax, GRAVITY
        cmp     ax, MAX_FALL
        jle     .store
        mov     ax, MAX_FALL
.store:
        mov     [mario_vy], ax
        call    MarioStepY
        call    DrawGameFrame
        call    FlipScreen
        dec     word [dying_timer]
        jnz     .out
        dec     word [lives]
        cmp     word [lives], 0
        je      .gameover
        mov     word [game_state], ST_LIFELOST
        mov     word [lifelost_timer], LIFELOST_FRAMES
        jmp     .out
.gameover:
        mov     word [game_state], ST_GAMEOVER
        call    FlushHits
.out:
        popa
        ret

; ----------------------------------------------------------------------
;  Name              : StateLifeLost
;  Purpose           : Displays the World 1-1 Lives Left screen for 2 s,
;                      then resets the level and resumes ST_PLAY.
;  Inputs            : [lifelost_timer].
;  Outputs           : Renders life-lost screen; resets level when timer ends.
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
StateLifeLost:
        pusha
        call    DrawLifeLost
        call    FlipScreen
        dec     word [lifelost_timer]
        jnz     .out
        call    ResetLevel
        mov     word [game_state], ST_PLAY
        call    FlushHits
.out:
        popa
        ret

; ----------------------------------------------------------------------
;  Name              : StateWin
;  Purpose           : Animates Mario sliding down the flagpole to base Y,
;                      entering the castle, adding time*50 bonus points,
;                      and transitioning to ST_COMPLETE.
;  Inputs            : [win_phase], [mario_y], [win_timer], [time_saved].
;  Outputs           : Updates [mario_y], [mario_hidden], [bonus_val],
;                      score, and [game_state].
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
StateWin:
        pusha
        cmp     byte [win_phase], 0
        jne     .walk
        add     word [mario_y], 2       ; slide down
        cmp     word [mario_y], FLAG_BASE_Y
        jl      .draw
        mov     word [mario_y], FLAG_BASE_Y
        mov     byte [win_phase], 1
        mov     byte [mario_hidden], 1  ; walks into the castle
        mov     word [win_timer], WIN_WALK_FRAMES
        jmp     .draw
.walk:
        dec     word [win_timer]
        jnz     .draw
        mov     ax, [score_lo]
        mov     [score_before_lo], ax
        mov     ax, [score_hi]
        mov     [score_before_hi], ax
        mov     ax, [time_saved]
        mov     dx, 50
        mul     dx                      ; time left * 50
        mov     [bonus_val], ax
        push    ax
        call    AddScore
        mov     word [game_state], ST_COMPLETE
        call    FlushHits
.draw:
        call    DrawGameFrame
        call    FlipScreen
        popa
        ret

; ----------------------------------------------------------------------
;  Name              : StateComplete
;  Purpose           : Renders the Level Complete summary screen and
;                      returns to ST_TITLE when Enter is pressed.
;  Inputs            : [keyhit+KEY_ENTER].
;  Outputs           : Renders screen and updates [game_state] on Enter.
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
StateComplete:
        pusha
        call    DrawComplete
        call    FlipScreen
        push    word KEY_ENTER
        call    ConsumeKey
        cmp     al, 0
        je      .out
        mov     word [game_state], ST_TITLE
        call    FlushHits
.out:
        popa
        ret

; ----------------------------------------------------------------------
;  Name              : StateGameOver
;  Purpose           : Renders the Game Over summary screen and returns
;                      to ST_TITLE when Enter is pressed.
;  Inputs            : [keyhit+KEY_ENTER].
;  Outputs           : Renders screen and updates [game_state] on Enter.
;  Registers Changed : None (PUSHA/POPA).
; ----------------------------------------------------------------------
StateGameOver:
        pusha
        call    DrawGameOver
        call    FlipScreen
        push    word KEY_ENTER
        call    ConsumeKey
        cmp     al, 0
        je      .out
        mov     word [game_state], ST_TITLE
        call    FlushHits
.out:
        popa
        ret

; ======================================================================
;  DATA
; ======================================================================
; ---- state jump table (index = state number) ----
state_table     dw StateTitle, StatePlaying, StatePaused, StateDying
                dw StateLifeLost, StateWin, StateComplete, StateGameOver
                dw StateNone

; ---- interrupt / timer data ----
old_int09       dd 0
old_int08       dd 0
tick_count      dw 0
last_tick       dw 0
tick_elapsed    dw 0
chain_phase     db 0
e0_flag         db 0
fb_seg          dw 0
font_off        dw 0
font_seg        dw 0
keys            times 128 db 0          ; 1 = key is held
keyhit          times 128 db 0          ; 1 = key was pressed, not yet used

; ---- general game variables ----
game_state      dw ST_TITLE
menu_sel        db 0
first_col       dw 0
camera_x        dw 0
score_lo        dw 0
score_hi        dw 0
coins           dw 0
lives           dw 3
time_left       dw 300
clock_acc       dw 0
frame_cnt       dw 0
dying_timer     dw 0
lifelost_timer  dw 0
win_timer       dw 0
win_phase       db 0
time_saved      dw 0
score_before_lo dw 0
score_before_hi dw 0
bonus_val       dw 0
flag_hit        db 0
flag_col        dw 0
mario_hidden    db 0

; ---- hero data (positions are whole pixels + 8-bit fraction) ----
mario_x         dw 32                   ; world x of the left edge of the sprite
mario_xf        db 0
mario_y         dw 160                  ; world y of the feet (first pixel below)
mario_yf        db 0
mario_vx        dw 0                    ; 8.8 fixed point, signed
mario_vy        dw 0
mario_prev_y    dw 160
on_ground       db 1
facing          db 0                    ; 0 right, 1 left
jump_prev       db 0
jump_active     db 0
hp              db 1                    ; health 1 or 2
form            db 0                    ; 0 small, 1 super
invuln          dw 0
stomp_chain     dw 0

; ---- text buffers ----
glyph_buf       times 8 db 0
numbuf          times 16 db 0

; ---- tables ----
chain_pts       dw 100, 200, 400, 500, 800, 1000, 2000, 4000, 5000, 8000
small_pose      dw gfx_mario_stand, gfx_mario_run, gfx_mario_jump
super_pose      dw gfx_super_stand_bot, gfx_super_run_bot, gfx_super_jump_bot
tile_addr       dw gfx_ground, gfx_ground, gfx_brick, gfx_qblock, gfx_qblock
                dw gfx_empty, gfx_pipe_tl, gfx_pipe_tr, gfx_pipe_bl
                dw gfx_pipe_br, gfx_stair, gfx_coin, gfx_flag, gfx_dirt

; palette: colour number, red, green, blue (0..63 each); 0FFh ends the list
pal_table       db 32, 63, 46, 30       ; skin
                db 33, 24, 40, 63       ; sky
                db 34, 52, 22, 10       ; brick
                db 35, 30, 14, 4        ; dark brown
                db 36, 10, 44, 4        ; grass
                db 37, 56, 44, 24       ; tan
                db 38, 63, 44, 8        ; orange
                db 0FFh, 0, 0, 0
; characters used by the sprite art and the colour each one means
pal_chars       db ".kwrRbnNsyogGptmB"
pal_vals        db 0,16,15,12,4,1,6,35,32,14,38,36,2,10,37,8,34
; characters used by the level text; position in the string = tile code
tile_chars      db ".GBQMEabcdSCF"

; ---- texts ----
s_nomem         db "Not enough memory.", 13, 10, "$"
s_title1        db "SUPER MARIO", 0
s_title2        db "E N G I N E", 0
s_start         db "START GAME", 0
s_exit          db "EXIT", 0
s_team          db "GHULAM SHABIR | M.KALEEM | AHMAD MUJTABA", 0
s_score         db "SCORE", 0
s_coins         db "COINS", 0
s_world         db "WORLD", 0
s_time          db "TIME", 0
s_lives         db "LIVES", 0
s_health        db "HEALTH", 0
s_worldval      db "1-1", 0
s_paused        db "P A U S E D", 0
s_resume        db "Press P to resume", 0
s_worldbig      db "WORLD 1-1", 0
s_liveslft      db "LIVES LEFT", 0
s_gameover      db "GAME OVER", 0
s_final         db "Final Score:", 0
s_coinslab      db "Coins:", 0
s_timelab       db "Time:", 0
s_entertitle    db "Press ENTER for the title", 0
s_lvlcomp       db "LEVEL COMPLETE!", 0
s_score2        db "SCORE", 0
s_coins2        db "COINS", 0
s_timeleft      db "TIME LEFT", 0
s_x50           db " x 50", 0
s_timebonus     db "TIME BONUS", 0
s_finalscore    db "FINAL SCORE", 0
s_cont          db "Press ENTER to continue", 0

; ---- enemy table: 12 records of 16 bytes (type, state, x, y, acc, dir, timer, grace)
%macro ENEMY 2                          ; type, tile column  (stands on the ground)
        db      %1, S_WAIT
        dw      %2*16, 160
        db      0, 0FFh, 0, 0           ; acc, direction left, timer, grace
        times 6 db 0
%endmacro
%macro NOENEMY 0
        times 16 db 0
%endmacro
enemy_init:
        ENEMY   T_GOOMBA, 11
        ENEMY   T_GOOMBA, 15
        ENEMY   T_GOOMBA, 18
        ENEMY   T_KOOPA, 27
        ENEMY   T_GOOMBA, 36
        ENEMY   T_KOOPA, 46
        NOENEMY                         ; free slots for mushrooms
        NOENEMY
        NOENEMY
        NOENEMY
        NOENEMY
        NOENEMY
enemies         times MAX_ENT*E_SIZE db 0

; ---- level maps ----
map_orig        times MAP_SIZE db 0     ; never changed after start-up
map_work        times MAP_SIZE db 0     ; changed by blocks and coins

; ---- level design as text (60 columns x 12 rows) ----
; . sky   G ground   B brick   Q ?-coin   M ?-mushroom   E empty block
; a b pipe top-left/right   c d pipe body-left/right   S stair   C coin   F flag
level_text:
        db "............................................................"        ; row 0
        db "............................................................"        ; row 1
        db "........................................................F..."        ; row 2
        db "........................................................F..."        ; row 3
        db "........................................................F..."        ; row 4
        db "........................................................F..."        ; row 5
        db "........M...BQBQB...........Q....BBMBB.......CC.....S...F..."        ; row 6
        db "........................CC....ab.........CCC.......SS...F..."        ; row 7
        db "....CCC.............ab........cd..................SSS...F..."        ; row 8
        db "....................cd........cd.................SSSS...S..."        ; row 9
        db "GGGGGGGGGGGGGGGGGGGGGGGG..GGGGGGGGGGGGGGG...GGGGGGGGGGGGGGGG"        ; row 10
        db "GGGGGGGGGGGGGGGGGGGGGGGG..GGGGGGGGGGGGGGG...GGGGGGGGGGGGGGGG"        ; row 11

; ---- sprite art as text, 16 x 16 characters each (see pal_chars) ----
gfx_start:
gfx_ground:
        db "pppppppppppppppp"
        db "gggggggggggggggg"
        db "gggggggggggggggg"
        db "GGGGGGGGGGGGGGGG"
        db "nnnnnnnnnnnnnnnn"
        db "nnnNnnnnnnnnNnnn"
        db "nnnnnnnnnnnnnnnn"
        db "nnnnnnNnnnnnnnnn"
        db "nnnnnnnnnnnnnnnn"
        db "nnNnnnnnnnnnnnNn"
        db "nnnnnnnnnnnnnnnn"
        db "nnnnnnnnnNnnnnnn"
        db "nnnnnnnnnnnnnnnn"
        db "nnnNnnnnnnnnnnnn"
        db "nnnnnnnnnnnnNnnn"
        db "nnnnnnnnnnnnnnnn"
gfx_brick:
        db "mmmmmmmmmmmmmmmm"
        db "BBBBBBBmBBBBBBBB"
        db "BBBBBBBmBBBBBBBB"
        db "BBBBBBBmBBBBBBBB"
        db "mmmmmmmmmmmmmmmm"
        db "BBBmBBBBBBBmBBBB"
        db "BBBmBBBBBBBmBBBB"
        db "BBBmBBBBBBBmBBBB"
        db "mmmmmmmmmmmmmmmm"
        db "BBBBBBBmBBBBBBBB"
        db "BBBBBBBmBBBBBBBB"
        db "BBBBBBBmBBBBBBBB"
        db "mmmmmmmmmmmmmmmm"
        db "BBBmBBBBBBBmBBBB"
        db "BBBmBBBBBBBmBBBB"
        db "BBBmBBBBBBBmBBBB"
gfx_qblock:
        db "NNNNNNNNNNNNNNNN"
        db "NooooooooooooooN"
        db "NoooooyyyyyoooNN"
        db "NooooyyoooyyooNN"
        db "NooooyyoooyyooNN"
        db "NoooooooooyyooNN"
        db "NooooooooyyoooNN"
        db "NoooooooyyooooNN"
        db "NoooooooyyooooNN"
        db "NoooooooooooooNN"
        db "NoooooooyyooooNN"
        db "NoooooooyyooooNN"
        db "NooooooooooooooN"
        db "NooooooooooooooN"
        db "NooooooooooooooN"
        db "NNNNNNNNNNNNNNNN"
gfx_empty:
        db "NNNNNNNNNNNNNNNN"
        db "NnnnnnnnnnnnnnnN"
        db "NnNnnnnnnnnnnNnN"
        db "NnnnnnnnnnnnnnnN"
        db "NnnnnnnnnnnnnnnN"
        db "NnnnnnnnnnnnnnnN"
        db "NnnnnnnnnnnnnnnN"
        db "NnnnnnnnnnnnnnnN"
        db "NnnnnnnnnnnnnnnN"
        db "NnnnnnnnnnnnnnnN"
        db "NnnnnnnnnnnnnnnN"
        db "NnnnnnnnnnnnnnnN"
        db "NnnnnnnnnnnnnnnN"
        db "NnNnnnnnnnnnnNnN"
        db "NnnnnnnnnnnnnnnN"
        db "NNNNNNNNNNNNNNNN"
gfx_pipe_tl:
        db "kkkkkkkkkkkkkkkk"
        db "kppppppGGGGGGGGG"
        db "kpppppppGGGGGGGG"
        db "kppgggggGGGGGGGG"
        db "kppgggggGGGGGGGG"
        db "kppgggggGGGGGGGG"
        db "kppgggggGGGGGGGG"
        db "kkkkkkkkkkkkkkkk"
        db ".kppgggggGGGGGGG"
        db ".kppgggggGGGGGGG"
        db ".kppgggggGGGGGGG"
        db ".kppgggggGGGGGGG"
        db ".kppgggggGGGGGGG"
        db ".kppgggggGGGGGGG"
        db ".kppgggggGGGGGGG"
        db ".kppgggggGGGGGGG"
gfx_pipe_tr:
        db "kkkkkkkkkkkkkkkk"
        db "GGGGGGGGGGGGGGGk"
        db "GGGGGGGGGGGGGGGk"
        db "GGGGGGGGGGGGGGGk"
        db "GGGGGGGGGGGGGGGk"
        db "GGGGGGGGGGGGGGGk"
        db "GGGGGGGGGGGGGGGk"
        db "kkkkkkkkkkkkkkkk"
        db "GGGGGGGGGGGGGGk."
        db "GGGGGGGGGGGGGGk."
        db "GGGGGGGGGGGGGGk."
        db "GGGGGGGGGGGGGGk."
        db "GGGGGGGGGGGGGGk."
        db "GGGGGGGGGGGGGGk."
        db "GGGGGGGGGGGGGGk."
        db "GGGGGGGGGGGGGGk."
gfx_pipe_bl:
        db ".kppgggggGGGGGGG"
        db ".kppgggggGGGGGGG"
        db ".kppgggggGGGGGGG"
        db ".kppgggggGGGGGGG"
        db ".kppgggggGGGGGGG"
        db ".kppgggggGGGGGGG"
        db ".kppgggggGGGGGGG"
        db ".kppgggggGGGGGGG"
        db ".kppgggggGGGGGGG"
        db ".kppgggggGGGGGGG"
        db ".kppgggggGGGGGGG"
        db ".kppgggggGGGGGGG"
        db ".kppgggggGGGGGGG"
        db ".kppgggggGGGGGGG"
        db ".kppgggggGGGGGGG"
        db ".kppgggggGGGGGGG"
gfx_pipe_br:
        db "GGGGGGGGGGGGGGk."
        db "GGGGGGGGGGGGGGk."
        db "GGGGGGGGGGGGGGk."
        db "GGGGGGGGGGGGGGk."
        db "GGGGGGGGGGGGGGk."
        db "GGGGGGGGGGGGGGk."
        db "GGGGGGGGGGGGGGk."
        db "GGGGGGGGGGGGGGk."
        db "GGGGGGGGGGGGGGk."
        db "GGGGGGGGGGGGGGk."
        db "GGGGGGGGGGGGGGk."
        db "GGGGGGGGGGGGGGk."
        db "GGGGGGGGGGGGGGk."
        db "GGGGGGGGGGGGGGk."
        db "GGGGGGGGGGGGGGk."
        db "GGGGGGGGGGGGGGk."
gfx_stair:
        db "NNNNNNNNNNNNNNNN"
        db "NtttttttttttttnN"
        db "NtttttttttttttnN"
        db "NtttttttttttttnN"
        db "NtttttttttttttnN"
        db "NtttttttttttttnN"
        db "NtttttttttttttnN"
        db "NtttttttttttttnN"
        db "NtttttttttttttnN"
        db "NtttttttttttttnN"
        db "NtttttttttttttnN"
        db "NtttttttttttttnN"
        db "NtttttttttttttnN"
        db "NtttttttttttttnN"
        db "NnnnnnnnnnnnnnnN"
        db "NNNNNNNNNNNNNNNN"
gfx_coin:
        db "................"
        db "......yyyy......"
        db ".....yyyyyy....."
        db "....yyyooyyy...."
        db "....yyoyyyyy...."
        db "....yyoyyyyy...."
        db "....yyoyyyyy...."
        db "....yyoyyyyy...."
        db "....yyoyyyyy...."
        db "....yyoyyyyy...."
        db "....yyyooyyy...."
        db ".....yyyyyy....."
        db "......yyyy......"
        db "................"
        db "................"
        db "................"
gfx_flag:
        db "......GGGG......"
        db ".....GggggG....."
        db ".....GggggG....."
        db "......GGGG......"
        db "......kGGk......"
        db "......kGGk......"
        db "......kGGk......"
        db "......kGGk......"
        db "......kGGk......"
        db "......kGGk......"
        db "......kGGk......"
        db "......kGGk......"
        db "......kGGk......"
        db "......kGGk......"
        db "......kGGk......"
        db "......kGGk......"
gfx_mario_stand:
        db "....rrrrrr......"
        db "...rrrrrrrrr...."
        db "...NNNssNs......"
        db "..NsNsssNsss...."
        db "..NsNNsssNsss..."
        db "..NNsssssNNNN..."
        db "....sssssssss..."
        db "...rrbrrrrr....."
        db "..rrrbrrbrrr...."
        db ".rrrrbbbbrrrr..."
        db ".ssrbybbybrss..."
        db ".sssbbbbbbsss..."
        db "..sbbbbbbbbs...."
        db "...bbb..bbb....."
        db "..NNN....NNN...."
        db ".NNNN....NNNN..."
gfx_mario_run:
        db "....rrrrrr......"
        db "...rrrrrrrrr...."
        db "...NNNssNs......"
        db "..NsNsssNsss...."
        db "..NsNNsssNsss..."
        db "..NNsssssNNNN..."
        db "....sssssssss..."
        db "..rrrrbrrrr....."
        db ".rrrrrrbbrrr...."
        db ".ssrrbbbbbbr...."
        db ".sssbbbbbbbs...."
        db "..sbbbbbbbss...."
        db "...bbbbbbbb....."
        db "..NNNN..bbb....."
        db ".NNNN....NNN...."
        db ".NN.......NNN..."
gfx_mario_jump:
        db "....rrrrrr..ss.."
        db "...rrrrrrrrrsss."
        db "...NNNssNs.sss.."
        db "..NsNsssNsss...."
        db "..NsNNsssNsss..."
        db "..NNsssssNNNN..."
        db "....sssssssss..."
        db "..rrrrbrrrrrr..."
        db ".rrrrrbbrrrrrr.."
        db "ssrrrbbbbbrrr..."
        db "sssbbbbbbbbb...."
        db "ssbbbbbbbbbb...."
        db "..bbbbbbbbbb...."
        db "..NNN...bbbb...."
        db ".NNNN...NNNN...."
        db ".NNN....NNNN...."
gfx_super_top:
        db ".....rrrrrr....."
        db "....rrrrrrrrr..."
        db "....NNNssNs....."
        db "...NsNsssNsss..."
        db "...NsNNsssNsss.."
        db "...NNsssssNNNN.."
        db ".....sssssss...."
        db "....rrrrrrrr...."
        db "...rrrrbrrrrr..."
        db "..rrrrrbrrrrrr.."
        db "..rrrrbbbbrrrr.."
        db "..ssrbbbbbbrss.."
        db "..sssbbbbbbssss."
        db "..sssbybbybsss.."
        db "...sbbbbbbbbs..."
        db "....bbbbbbbb...."
gfx_super_stand_bot:
        db "....bbbbbbbb...."
        db "....bbbbbbbb...."
        db "....bbbbbbbb...."
        db "....bbbbbbbb...."
        db "....bbb..bbb...."
        db "....bbb..bbb...."
        db "....bbb..bbb...."
        db "....bbb..bbb...."
        db "....bbb..bbb...."
        db "....bbb..bbb...."
        db "....bbb..bbb...."
        db "....bbb..bbb...."
        db "...NNNN..NNNN..."
        db "..NNNNN..NNNNN.."
        db "..NNNNN..NNNNN.."
        db "..NNNN....NNNN.."
gfx_super_run_bot:
        db "....bbbbbbbb...."
        db "....bbbbbbbb...."
        db "....bbbbbbbb...."
        db "....bbbbbbbb...."
        db "...bbbb..bbb...."
        db "...bbb....bbb..."
        db "..bbb......bbb.."
        db "..bbb......bbb.."
        db ".NNNN.......bbb."
        db ".NNNN.......bbb."
        db "............bbb."
        db "...........NNNN."
        db "...........NNNN."
        db "................"
        db "................"
        db "................"
gfx_super_jump_bot:
        db "....bbbbbbbb...."
        db "...bbbbbbbbb...."
        db "..bbbbbbbbbb...."
        db "..bbbb..bbbb...."
        db ".bbbb....bbb...."
        db ".bbb.....bbb...."
        db "NNNN.....bbb...."
        db "NNNN.....NNNN..."
        db "NNN......NNNN..."
        db "................"
        db "................"
        db "................"
        db "................"
        db "................"
        db "................"
        db "................"
gfx_goomba:
        db "................"
        db "......nnnn......"
        db "....nnnnnnnn...."
        db "...nnnnnnnnnn..."
        db "..nnwwnnnnwwnn.."
        db "..nnwkwnnwkwnn.."
        db ".nnnwkwnnwkwnnn."
        db ".nnnnnnnnnnnnnn."
        db ".nnnnnnnnnnnnnn."
        db "..nnnsssssnnn..."
        db "....ssssssss...."
        db "...ssssssssss..."
        db "..kkkssssskkk..."
        db "..kkkk...kkkk..."
        db "..kkk.....kkk..."
        db "................"
gfx_goomba_flat:
        db "................"
        db "................"
        db "................"
        db "................"
        db "................"
        db "................"
        db "................"
        db "................"
        db "................"
        db "....nnnnnnnn...."
        db "..nnnnnnnnnnnn.."
        db ".nnwknnnnwknnn.."
        db ".nnnnnnnnnnnnn.."
        db "..sssssssssss..."
        db "..kkk.....kkk..."
        db "................"
gfx_koopa:
        db "....gg.........."
        db "...gggg........."
        db "..ggyggg........"
        db "..gggggg........"
        db "...ggyyy........"
        db "....yyyy..GGGG.."
        db "...yyyyyyGggggG."
        db "...yyyyyyGgyygG."
        db "..yyyyyyyGggggG."
        db "..yyyyyyyyGGGGy."
        db "...yyyyyyyyyyy.."
        db "....yyyyyyyyy..."
        db "....yy....yyy..."
        db "...yyy....yyy..."
        db "..yyyy....yyyy.."
        db "................"
gfx_shell:
        db "................"
        db "................"
        db "................"
        db "................"
        db "................"
        db "......GGGG......"
        db "....GGggggGG...."
        db "...GgggGGgggG..."
        db "..GggGggggGggG.."
        db "..GgGGggggGGgG.."
        db "..GggggggggggG.."
        db "..wwGggggggGww.."
        db "..wwwwwwwwwwww.."
        db "...wwwwwwwwww..."
        db "................"
        db "................"
gfx_mushroom:
        db "................"
        db "......rrrr......"
        db "....rrwwwwrr...."
        db "...rwwwrrwwwr..."
        db "..rrwwwrrwwwrr.."
        db "..rrrrrrrrrrrr.."
        db "..rwwrrrrrrwwr.."
        db "..rwwrrrrrrwwr.."
        db "..rrrrrrrrrrrr.."
        db "....wwsssswww..."
        db "....wsskssskw..."
        db "....wsssssssw..."
        db ".....wwsssww...."
        db "......wwwww....."
        db "................"
        db "................"
gfx_dirt:
        db "nnnnnnnnnnnnnnnn"
        db "nnnNnnnnnnnnNnnn"
        db "nnnnnnnnnnnnnnnn"
        db "nnnnnnNnnnnnnnnn"
        db "nnnnnnnnnnnnnnnn"
        db "nnNnnnnnnnnnnnNn"
        db "nnnnnnnnnnnnnnnn"
        db "nnnnnnnnnNnnnnnn"
        db "nnnnnnnnnnnnnnnn"
        db "nnnNnnnnnnnnnnnn"
        db "nnnnnnnnnnnnNnnn"
        db "nnnnnnnnnnnnnnnn"
        db "nnNnnnnnnnnNnnnn"
        db "nnnnnnnnnnnnnnnn"
        db "nnnnnNnnnnnnnnNn"
        db "nnnnnnnnnnnnnnnn"
gfx_end:
GFX_BYTES       equ gfx_end - gfx_start
