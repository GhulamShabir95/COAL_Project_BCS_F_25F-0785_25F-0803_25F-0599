; MODULE 8 — Timer and Game Clock
; Exact procedure extracts from the project source mario.asm.
; Reference/commit files only: they are NOT standalone programs.
; They use shared constants, variables, and procedures from mario.asm.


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
