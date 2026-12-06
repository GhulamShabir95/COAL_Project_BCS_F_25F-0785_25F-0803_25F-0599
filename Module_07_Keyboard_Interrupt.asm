; MODULE 7 — Keyboard Interrupt Handler
; Exact procedure extracts from the project source mario.asm.
; Reference/commit files only: they are NOT standalone programs.
; They use shared constants, variables, and procedures from mario.asm.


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
