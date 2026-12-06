; MODULE 10 — Collision Detection and End Checks
; Exact procedure extracts from the project source mario.asm.
; Reference/commit files only: they are NOT standalone programs.
; They use shared constants, variables, and procedures from mario.asm.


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
