; MODULE 9 — Player Movement and Physics
; Exact procedure extracts from the project source mario.asm.
; Reference/commit files only: they are NOT standalone programs.
; They use shared constants, variables, and procedures from mario.asm.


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
