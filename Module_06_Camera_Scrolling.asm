; ======================================================================
; MODULE 6: CAMERA & SCROLLING
; Project: Super Mario Engine
; Owner: M. Kaleem (25F-0599)
;
; This is the exact UpdateCamera procedure from the project's mario.asm.
; It is a module extract, not a standalone .COM program.
; Required project symbols: mario_x, mario_vx, mario_xf, camera_x,
; and MAX_CAM (defined as 640 in the main project source).
; ======================================================================

; ----------------------------------------------------------------------
; Name              : UpdateCamera
; Purpose           : Advances [camera_x] forward when Mario passes screen
;                     midpoint X = 160, clamps to [0, 640], prevents
;                     backward scrolling, and blocks Mario at left edge.
; Inputs            : [mario_x], [camera_x].
; Outputs           : Updates [camera_x] and clamps [mario_x].
; Registers Changed : None.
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
