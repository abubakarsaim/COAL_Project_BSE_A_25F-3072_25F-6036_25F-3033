; COAL platform engine | 8086
; Assemble with: nasm -f bin MARIO.ASM -o MARIO.COM

bits 16
cpu 8086
org 100h
section .text
jmp Start

; ================================================================
; CONSTANTS AND DATA OFFSETS
; ================================================================
; G_ offsets index the game array. E_ offsets index one enemy or item.
; Each ordinary call pushes word arguments right to left. [BP+4] is the first.
; RET n removes n argument bytes. General and segment registers are preserved
; except for a documented AX result. Arithmetic flags may change.
SCREEN_W equ 320
SCREEN_H equ 200
MAP_W equ 60
MAP_H equ 12
MAP_BYTES equ 720
TITLE equ 0
PLAYING equ 1
PAUSED equ 2
DYING equ 3
LIFE_LOST equ 4
WIN_SEQUENCE equ 5
LEVEL_COMPLETE equ 6
GAME_OVER equ 7
EXIT equ 8
LEFT equ 04Bh
RIGHT equ 04Dh
UP equ 048h
DOWN equ 050h
SPACE equ 039h
SHIFT equ 02Ah
KEY_ENTER equ 01Ch
ESCAPE equ 001h
PAUSEKEY equ 019h
ENEMY_COUNT equ 8
ITEM_COUNT equ 2
WALK_ACC equ 87
FRICTION equ 43
BRAKE equ 174
WALK_MAX equ 633
RUN_MAX equ 1055
GRAVITY equ 174
FALL_MAX equ 1687
JUMP_SPEED equ -2400
JUMP_CUT equ -844
BOUNCE_SPEED equ -1265
HELD_BOUNCE equ -1700
GOOMBA_SPEED equ 211
KOOPA_SPEED equ 316
SHELL_SPEED equ 1265
MUSHROOM_SPEED equ 422
; Simple byte offsets for ent data
E_TYPE                   equ 0 ; 1 goomba, 2 koopa, 3 mushroom
E_STATE                  equ 2 ; 0 dormant, 1 walk, 2 flat, 3 shell, 4 sliding, 5 removed
E_X                      equ 4 ; extended position: low 8.8 word and signed region
E_Y                      equ 8
E_VX                     equ 12
E_VY                     equ 14
E_DIR                    equ 16
E_TIMER                  equ 18
E_GRACE                  equ 20
ENEMY_BYTES              equ 22
; Simple byte offsets for the shared game-data byte array
G_STATE                  equ 0
G_MENU                   equ 2
G_FRAME                  equ 4
G_ELAPSED                equ 6
G_CAMERA                 equ 8
G_SCORE                  equ 10
G_COINS                  equ 14
G_LIVES                  equ 16
G_HP                     equ 18
G_HEIGHT                 equ 20
G_X                      equ 22
G_Y                      equ 26
G_VX                     equ 30
G_VY                     equ 32
G_HX                     equ 34
G_HY                     equ 36
G_PREVIOUS_FEET          equ 38
G_GROUNDED               equ 40
G_FACING                 equ 42
G_INVULN                 equ 44
G_CHAIN                  equ 46
G_TIME                   equ 48
G_PHASE                  equ 50
G_HITX                   equ 54
G_HITY                   equ 56
G_WIN_START              equ 58
G_POLE_POINTS            equ 60
G_POP_X                  equ 62
G_POP_Y                  equ 64
G_POP_TIMER              equ 66
G_BONUS                  equ 68
G_BUFFER                 equ 70
G_LAST_DIRECTION         equ 72
G_HELD                   equ 74
G_EDGE                   equ 202
G_KEYS                   equ 330
G_PRESSED                equ 458
G_MAP                    equ 586
G_ENEMIES                equ 1306
G_ITEMS                  equ 1482
GAME_BYTES               equ 1526


; ================================================================
; STARTUP, MEMORY AND INTERRUPTS
; ================================================================
; Start: DOS loader entry. Establish one program segment and an owned stack.
; Input: DOS COM loader environment. Output: never returns. Registers: initialised.
Start:
 cli
 mov ax,cs
 mov ss,ax
 mov sp,StackTop
 mov ds,ax
 mov es,ax
 sti
 cld
 mov bx,1000h   ; keep 64 KB for the COM program and its stack
 mov ah,4Ah
 int 21h
 jnc short .skipLongJump129
 jmp near MemoryFailure
.skipLongJump129:
 mov bx,0FA0h   ; 4,000 paragraphs of 16 bytes for the frame buffer
 mov ah,48h
 int 21h
 jnc short .skipLongJump133
 jmp near MemoryFailure
.skipLongJump133:
 mov [Game+G_BUFFER],ax
 mov ax,0013h
 int 10h
 ; Load the 16 game colours through the BIOS. ES:DX points to RGB triples.
 push cs
 pop es
 mov dx,Palette
 xor bx,bx
 mov cx,16
 mov ax,1012h
 int 10h
 mov ax,3509h   ; DOS returns the old keyboard handler in ES:BX
 int 21h
 mov [OldKeyboard],bx
 mov [OldKeyboard+2],es
 mov ax,351Ch
 int 21h
 mov [OldTimer],bx
 mov [OldTimer+2],es
 mov dx,KeyISR
 mov ax,2509h
 int 21h
 mov dx,TimerISR
 mov ax,251Ch
 int 21h
 mov byte [Hooked],1
 mov si,Game
 ; NewGame(si)
 push si
 call NewGame
 mov word [si+G_STATE],TITLE
 mov ax,[Ticks]
 mov [Consumed],ax
.main:
 cli
 mov ax,[Ticks]
 cmp ax,[Consumed]
 jne .tick
 sti
 hlt   ; sleep until an interrupt wakes the processor
 jmp .main
.tick:
 inc word [Consumed]
 sti
 ; Snapshot(si)
 push si
 call Snapshot
 ; Dispatch(si)
 push si
 call Dispatch
 cmp word [si+G_STATE],EXIT
 je CleanExit
 ; Render(si)
 push si
 call Render
 ; Present(si)
 push si
 call Present
 jmp .main
MemoryFailure:
 mov ax,cs
 mov ds,ax
 mov dx,MemoryMessage
 mov ah,09h
 int 21h
 mov ax,4C01h
 int 21h
; CleanExit: single termination path. Restore vectors before DOS reclaims code.
; Inputs: resource ownership flags. Output: DOS return. No caller resumes.
CleanExit:
 cmp byte [Hooked],0
 je .video
 lds dx,[OldKeyboard]   ; restore the saved segment and offset into DS:DX
 mov ax,2509h
 int 21h
 mov ax,cs
 mov ds,ax
 lds dx,[OldTimer]
 mov ax,251Ch
 int 21h
 mov ax,cs
 mov ds,ax
 mov byte [Hooked],0
.video:
 mov ax,0003h
 int 10h
 mov ax,[Game+G_BUFFER]
 or ax,ax
 jz .exit
 mov es,ax
 mov ah,49h
 int 21h
.exit:
 mov ax,4C00h
 int 21h
; KeyISR: IRQ1 consumes one scan byte. No DOS calls; exactly one PIC EOI.
; Inputs: port 60h. Output: held/edge tables. All interrupted registers preserved.
KeyISR:
 push ax
 push bx
 push ds
 push si
 push cs
 pop ds
 mov si,Game
 in al,60h   ; read the scan code before acknowledging the keyboard
 mov bl,al
 in al,61h
 mov ah,al
 or al,80h
 out 61h,al
 mov al,ah
 out 61h,al
 mov al,bl
 cmp byte [SkipBytes],0
 je .prefix
 dec byte [SkipBytes]
 jmp .ack
.prefix:
 cmp al,0E1h
 jne .e0
 mov byte [SkipBytes],5
 jmp .ack
.e0:
 cmp al,0E0h
 jne .code
 mov byte [Prefix],1
 jmp .ack
.code:
 cmp byte [Prefix],0
 je .normal
 mov byte [Prefix],0
 mov ah,al
 and ah,7Fh
 cmp ah,2Ah
 je .ack
 cmp ah,36h
 je .ack
.normal:
 xor bh,bh
 and bx,7Fh
 test al,80h   ; bit 7 distinguishes release from press
 jnz .release
 cmp byte [si+bx+G_HELD],0
 jne .set
 mov byte [si+bx+G_EDGE],1
 cmp bx,LEFT
 je .direction
 cmp bx,RIGHT
 jne .set
.direction:
 mov [si+G_LAST_DIRECTION],bx
.set:
 mov byte [si+bx+G_HELD],1
 jmp .ack
.release:
 mov byte [si+bx+G_HELD],0
.ack:
 mov al,20h
 out 20h,al   ; tell the PIC this keyboard interrupt is complete
 pop si
 pop ds
 pop bx
 pop ax
 iret
; TimerISR: BIOS user hook. Only increment ticks then tail-chain original 1Ch.
; Inputs: BIOS timer call. Outputs: Ticks. Registers/flags preserved by IRET chain.
TimerISR:
 pushf
 inc word [cs:Ticks]
 popf
 jmp far [cs:OldTimer]   ; let the previous timer handler finish the interrupt
; Snapshot(game*): atomic copy of held keys and one-shot presses; clears ISR edges.
Snapshot:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 pushf
 cli
 mov cx,128
 xor bx,bx
.loop:
 mov al,[si+bx+G_HELD]
 mov [si+bx+G_KEYS],al
 mov al,[si+bx+G_EDGE]
 mov [si+bx+G_PRESSED],al
 mov byte [si+bx+G_EDGE],0
 inc bx
 dec cx
 jnz .loop
 popf
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
Palette:
 db 0,0,0, 7,12,25, 15,32,48, 24,44,57
 db 47,20,13, 63,49,17, 15,43,25, 7,27,16
 db 62,61,53, 63,25,20, 40,24,14, 55,39,24
 db 9,27,35, 19,46,47, 36,43,48, 63,63,63


; ================================================================
; DRAWING AND SCREENS
; ================================================================
; FillRect(game*,x,y,w,h,colour): clip signed geometry, draw into owned buffer.
; Outputs none. Registers preserved. Locals hold the clipped rectangle.
FillRect:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 sub sp,8 ; local variables below BP-16
 mov si,[bp+4]
 mov ax,[bp+6]
 mov bx,[bp+8]
 mov cx,[bp+10]
 mov dx,[bp+12]
 or cx,cx
 jle .done
 or dx,dx
 jle .done
 or ax,ax
 jns .xok
 add cx,ax   ; discard the part of the rectangle left of the screen
 xor ax,ax
.xok:
 or bx,bx
 jns .yok
 add dx,bx
 xor bx,bx
.yok:
 cmp ax,320
 jge .done
 cmp bx,200
 jge .done
 cmp cx,0
 jle .done
 cmp dx,0
 jle .done
 mov di,ax
 add di,cx
 cmp di,320
 jle .right
 mov cx,320
 sub cx,ax
.right:
 mov di,bx
 add di,dx
 cmp di,200
 jle .bottom
 mov dx,200
 sub dx,bx
.bottom:
 mov [bp-18],cx
 mov di,bx
 mov cl,8
 shl di,cl
 mov cx,bx
 push ax
 mov ax,cx
 mov cl,6
 shl ax,cl
 add di,ax
 pop ax
 add di,ax
 mov ax,[si+G_BUFFER]
 mov es,ax
 mov ax,[bp+14]
 cld
.row:
 mov cx,[bp-18]
 rep stosb
 add di,320
 sub di,[bp-18]
 dec dx
 jnz .row
.done:
 add sp,8 ; release local variables
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 12
; PutPixel(game*,x,y,colour): bounds-safe one-pixel rectangle.
PutPixel:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 push dx
 ; FillRect(si, [bp+6], [bp+8], 1, 1, [bp+10])
 push word [bp+10]
 mov dx,1
 push dx
 mov dx,1
 push dx
 push word [bp+8]
 push word [bp+6]
 push si
 call FillRect
 pop dx
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 8
; DrawSprite(game*,x,y,bitmap*,flags): transparent index 0, horizontal mirror bit 0.
; Bitmap begins with width,height words. All four screen edges clipped before writes.
DrawSprite:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 sub sp,4 ; local variables below BP-16
 mov si,[bp+4]
 mov ax,[si+G_BUFFER]
 mov es,ax
 mov word [bp-18],0
.row:
 mov bx,[bp+10]
 mov ax,[bp-18]
 cmp ax,[bx+2]
 jge .done
 add ax,[bp+8]
 cmp ax,0
 jl .next
 cmp ax,200
 jge .next
 mov di,ax
 mov cl,8
 shl di,cl
 mov cl,6
 shl ax,cl
 add di,ax
 add di,[bp+6]
 mov ax,[bp-18]
 mul word [bx]
 mov cx,[bx]
 lea si,[bx+4]
 add si,ax
 mov bx,1
 test word [bp+12],1
 jz .forward
 add si,cx
 dec si
 mov bx,-1
.forward:
 mov dx,[bp+6]
.pixel:
 mov al,[si]
 add si,bx
 or al,al
 jz .skip    ; palette index zero is transparent
 cmp dx,0
 jl .skip
 cmp dx,320
 jge .skip
 mov [es:di],al
.skip:
 inc di
 inc dx
 dec cx
 jnz .pixel
.next:
 inc word [bp-18]
 jmp .row
.done:
 add sp,4 ; release local variables
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 10
; DrawGlyph(game*,x,y,rows*,colour,scale): original 3x 5 bitmap glyph.
DrawGlyph:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 sub sp,4 ; local variables below BP-16
 mov si,[bp+4]
 mov word [bp-18],0
.row:
 mov word [bp-20],0
.col:
 mov bx,[bp+10]
 add bx,[bp-18]
 mov al,[bx]
 mov dx,4
 mov cx,[bp-20]
 shr dx,cl
 test al,dl
 jz .next
 mov ax,[bp-20]
 mul word [bp+14]
 add ax,[bp+6]
 mov bx,ax
 mov ax,[bp-18]
 mul word [bp+14]
 add ax,[bp+8]
 ; FillRect(si, bx, ax, [bp+14], [bp+14], [bp+12])
 push word [bp+12]
 push word [bp+14]
 push word [bp+14]
 push ax
 push bx
 push si
 call FillRect
.next:
 inc word [bp-20]
 cmp word [bp-20],3
 jb .col
 inc word [bp-18]
 cmp word [bp-18],5
 jb .row
 add sp,4 ; release local variables
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 12
; Text(game*,x,y,string*,colour,scale): null-terminated original bitmap text.
Text:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 sub sp,4 ; local variables below BP-16
 mov si,[bp+4]
 mov ax,[bp+6]
 mov [bp-18],ax
 mov bx,[bp+10]
.loop:
 xor ax,ax
 mov al,[bx]
 inc bx
 or al,al
 jz .done
 cmp al,32
 jb .replace
 cmp al,90
 jbe .glyph
.replace:
 mov al,'?'
.glyph:
 sub ax,32
 mov dx,5
 mul dx
 add ax,Font
 ; DrawGlyph(si, [bp-18], [bp+8], ax, [bp+12], [bp+14])
 push word [bp+14]
 push word [bp+12]
 push ax
 push word [bp+8]
 push word [bp-18]
 push si
 call DrawGlyph
 mov ax,[bp+14]
 shl ax,1
 shl ax,1
 add [bp-18],ax
 jmp .loop
.done:
 add sp,4 ; release local variables
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 12
; Number(game*,x,y,lo,hi,digits,colour,scale): unsigned 32-bit decimal.
; Divide high word then low word by 10; push remainders and pop in display order.
Number:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 sub sp,16 ; local variables below BP-16
 mov si,[bp+4]
 mov ax,[bp+10]
 mov [bp-18],ax
 mov ax,[bp+12]
 mov [bp-20],ax
 mov cx,[bp+14]
 mov bx,10
.divide:
 xor dx,dx
 mov ax,[bp-20]
 div bx
 mov [bp-20],ax
 mov ax,[bp-18]
 div bx
 mov [bp-18],ax
 push dx
 dec cx
 jnz .divide
 lea di,[bp-32]
 mov cx,[bp+14]
.pop:
 pop ax
 add al,'0'
 mov [di],al
 inc di
 dec cx
 jnz .pop
 mov byte [di],0
 lea ax,[bp-32]
 ; Text(si, [bp+6], [bp+8], ax, [bp+16], [bp+18])
 push word [bp+18]
 push word [bp+16]
 push ax
 push word [bp+8]
 push word [bp+6]
 push si
 call Text
 add sp,16 ; release local variables
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 16
; ClearFrame(game*): REP STOSW clears all 64,000 bytes; sky occupies map area only.
ClearFrame:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 mov ax,[si+G_BUFFER]
 mov es,ax
 xor di,di
 mov ax,0202h
 mov cx,30720
 cld
 rep stosw
 xor ax,ax
 mov cx,1280
 rep stosw
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
; Present(game*): one full REP MOVSW from off-screen buffer to VGA.
Present:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 mov ax,[si+G_BUFFER]
 mov ds,ax
 mov ax,0A000h
 mov es,ax
 xor si,si
 xor di,di
 mov cx,32000   ; 32,000 words cover all 320 x 200 pixels
 cld
 rep movsw   ; copy the finished frame from DS:SI to VGA at ES:DI
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
; DrawTile(game*, screen_x, screen_y, tile_code): draw one original 16 px tile
; Inputs: BP+4 game pointer, BP+6 x, BP+8 y, BP+10 tile code
; Outputs: buffer pixels only. All general and segment registers preserved
DrawTile:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 mov ax,[bp+10]
 cmp ax,0
 je .done
 cmp ax,12
 ja .done
 shl ax,1
 mov bx,ax
 mov bx,[TilePointers+bx]
 cmp word [bp+8],32
 jne .draw
 cmp bx,TilePole
 jne .draw
 mov bx,TilePoleTop
.draw:
 xor dx,dx
 push dx
 push bx
 push word [bp+8]
 push word [bp+6]
 push si
 call DrawSprite
.done:
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 8

; DrawMap(game*): draw 21 bounded columns with the camera's pixel offset
; Input: BP+4 game pointer. Outputs: pixels only; all registers preserved
DrawMap:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 sub sp,8
 mov si,[bp+4]
 mov ax,[si+G_CAMERA]
 mov cl,4
 shr ax,cl
 mov [bp-18],ax
 mov word [bp-20],1
.row:
 mov ax,[bp-18]
 mov [bp-22],ax
 mov word [bp-24],21
.col:
 mov bx,[bp-22]
 cmp bx,60
 jge .nextcol
 mov ax,[bp-20]
 mov dx,60
 mul dx
 add bx,ax
 xor ax,ax
 mov al,[si+bx+G_MAP]   ; BX is the tile index: row times map width plus column
 mov bx,[bp-22]
 mov cl,4
 shl bx,cl
 sub bx,[si+G_CAMERA]
 mov dx,[bp-20]
 shl dx,cl
 push ax
 push dx
 push bx
 push si
 call DrawTile
.nextcol:
 inc word [bp-22]
 dec word [bp-24]
 jnz .col
 inc word [bp-20]
 cmp word [bp-20],12
 jb .row
 add sp,8 ; release local variables
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2

; DrawWorld(game*): bounded visible columns, entities, hero then fixed HUD.
DrawWorld:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 sub sp,8 ; local variables below BP-16
 mov si,[bp+4]
 ; ClearFrame(si)
 push si
 call ClearFrame
 ; Original simple skyline and castle decoration.
 push dx
 ; FillRect(si, 18, 43, 44, 6, 3)
 mov dx,3
 push dx
 mov dx,6
 push dx
 mov dx,44
 push dx
 mov dx,43
 push dx
 mov dx,18
 push dx
 push si
 call FillRect
 pop dx
 push dx
 ; FillRect(si, 29, 37, 22, 6, 3)
 mov dx,3
 push dx
 mov dx,6
 push dx
 mov dx,22
 push dx
 mov dx,37
 push dx
 mov dx,29
 push dx
 push si
 call FillRect
 pop dx
 push dx
 ; FillRect(si, 173, 58, 35, 5, 3)
 mov dx,3
 push dx
 mov dx,5
 push dx
 mov dx,35
 push dx
 mov dx,58
 push dx
 mov dx,173
 push dx
 push si
 call FillRect
 pop dx
 mov ax,896
 sub ax,[si+G_CAMERA]
 push dx
 ; DrawSprite(si, ax, 112, SpriteCastle, 0)
 mov dx,0
 push dx
 mov dx,SpriteCastle
 push dx
 mov dx,112
 push dx
 push ax
 push si
 call DrawSprite
 pop dx
 push si
 call DrawMap
 lea di,[si+G_ENEMIES]
 mov cx,ENEMY_COUNT+ITEM_COUNT
.entities:
 cmp word [di+E_STATE],0
 je .nextentity
 cmp word [di+E_STATE],5
 je .nextentity
 lea ax,[di+E_X]
 ; GetWhole(ax)
 push ax
 call GetWhole
 sub ax,[si+G_CAMERA]
 mov bx,ax
 lea ax,[di+E_Y]
 ; GetWhole(ax)
 push ax
 call GetWhole
 mov dx,SpriteGoomba
 cmp word [di+E_TYPE],1
 jne .koopa
 cmp word [di+E_STATE],2
 jne .drawentity
 mov dx,SpriteFlat
 jmp .drawentity
.koopa:
 mov dx,SpriteMushroom
 cmp word [di+E_TYPE],3
 je .drawentity
 mov dx,SpriteKoopa
 cmp word [di+E_STATE],3
 jb .drawentity
 mov dx,SpriteShell
.drawentity:
 push cx
 ; DrawSprite(si, bx, ax, dx, 0)
 mov cx,0
 push cx
 push dx
 push ax
 push bx
 push si
 call DrawSprite
 pop cx
.nextentity:
 add di,ENEMY_BYTES
 dec cx
 jnz .entities
 cmp word [si+G_STATE],WIN_SEQUENCE
 jne .hero
 cmp word [si+G_ELAPSED],18
 jae .hud
.hero:
 cmp word [si+G_INVULN],0
 je .pose
 test word [si+G_FRAME],1
 jnz .hud
.pose:
 mov bx,SpriteSmallStand
 cmp word [si+G_GROUNDED],0
 je .jump
 cmp word [si+G_VX],0
 je .form
 mov bx,SpriteSmallRun
 jmp .form
.jump:
 mov bx,SpriteSmallJump
.form:
 cmp word [si+G_HEIGHT],32
 jne .drawhero
 cmp bx,SpriteSmallRun
 je .superrun
 cmp bx,SpriteSmallJump
 je .superjump
 mov bx,SpriteSuperStand
 jmp .drawhero
.superrun:
 mov bx,SpriteSuperRun
 jmp .drawhero
.superjump:
 mov bx,SpriteSuperJump
.drawhero:
 mov ax,[si+G_HX]
 sub ax,[si+G_CAMERA]
 ; DrawSprite(si, ax, [si+G_HY], bx, [si+G_FACING])
 push word [si+G_FACING]
 push bx
 push word [si+G_HY]
 push ax
 push si
 call DrawSprite
.hud:
 cmp word [si+G_POP_TIMER],0
 je .nopop
 mov ax,[si+G_POP_X]
 sub ax,[si+G_CAMERA]
 push dx
 ; DrawSprite(si, ax, [si+G_POP_Y], SpriteCoin, 0)
 mov dx,0
 push dx
 mov dx,SpriteCoin
 push dx
 push word [si+G_POP_Y]
 push ax
 push si
 call DrawSprite
 pop dx
.nopop:
 ; DrawHUD(si)
 push si
 call DrawHUD
 add sp,8 ; release local variables
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
; DrawHUD(game*): two text rows, binary values converted only for display.
DrawHUD:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 push dx
 ; FillRect(si, 0, 0, 320, 16, 1)
 mov dx,1
 push dx
 mov dx,16
 push dx
 mov dx,320
 push dx
 mov dx,0
 push dx
 mov dx,0
 push dx
 push si
 call FillRect
 pop dx
 push dx
 ; Text(si, 4, 1, LabelScore, 8, 1)
 mov dx,1
 push dx
 mov dx,8
 push dx
 mov dx,LabelScore
 push dx
 mov dx,1
 push dx
 mov dx,4
 push dx
 push si
 call Text
 pop dx
 push dx
 ; Number(si, 4, 9, [si+G_SCORE], [si+G_SCORE+2], 6, 15, 1)
 mov dx,1
 push dx
 mov dx,15
 push dx
 mov dx,6
 push dx
 push word [si+G_SCORE+2]
 push word [si+G_SCORE]
 mov dx,9
 push dx
 mov dx,4
 push dx
 push si
 call Number
 pop dx
 push dx
 ; Text(si, 60, 1, LabelCoins, 8, 1)
 mov dx,1
 push dx
 mov dx,8
 push dx
 mov dx,LabelCoins
 push dx
 mov dx,1
 push dx
 mov dx,60
 push dx
 push si
 call Text
 pop dx
 push dx
 ; Text(si, 60, 9, TimesText, 8, 1)
 mov dx,1
 push dx
 mov dx,8
 push dx
 mov dx,TimesText
 push dx
 mov dx,9
 push dx
 mov dx,60
 push dx
 push si
 call Text
 pop dx
 push dx
 ; Number(si, 68, 9, [si+G_COINS], 0, 2, 5, 1)
 mov dx,1
 push dx
 mov dx,5
 push dx
 mov dx,2
 push dx
 mov dx,0
 push dx
 push word [si+G_COINS]
 mov dx,9
 push dx
 mov dx,68
 push dx
 push si
 call Number
 pop dx
 push dx
 ; Text(si, 104, 1, LabelWorld, 8, 1)
 mov dx,1
 push dx
 mov dx,8
 push dx
 mov dx,LabelWorld
 push dx
 mov dx,1
 push dx
 mov dx,104
 push dx
 push si
 call Text
 pop dx
 push dx
 ; Text(si, 104, 9, WorldText, 15, 1)
 mov dx,1
 push dx
 mov dx,15
 push dx
 mov dx,WorldText
 push dx
 mov dx,9
 push dx
 mov dx,104
 push dx
 push si
 call Text
 pop dx
 push dx
 ; Text(si, 152, 1, LabelTime, 8, 1)
 mov dx,1
 push dx
 mov dx,8
 push dx
 mov dx,LabelTime
 push dx
 mov dx,1
 push dx
 mov dx,152
 push dx
 push si
 call Text
 pop dx
 push dx
 ; Number(si, 152, 9, [si+G_TIME], 0, 3, 15, 1)
 mov dx,1
 push dx
 mov dx,15
 push dx
 mov dx,3
 push dx
 mov dx,0
 push dx
 push word [si+G_TIME]
 mov dx,9
 push dx
 mov dx,152
 push dx
 push si
 call Number
 pop dx
 push dx
 ; Text(si, 200, 1, LabelLives, 8, 1)
 mov dx,1
 push dx
 mov dx,8
 push dx
 mov dx,LabelLives
 push dx
 mov dx,1
 push dx
 mov dx,200
 push dx
 push si
 call Text
 pop dx
 push dx
 ; Text(si, 200, 9, TimesText, 8, 1)
 mov dx,1
 push dx
 mov dx,8
 push dx
 mov dx,TimesText
 push dx
 mov dx,9
 push dx
 mov dx,200
 push dx
 push si
 call Text
 pop dx
 push dx
 ; Number(si, 208, 9, [si+G_LIVES], 0, 2, 15, 1)
 mov dx,1
 push dx
 mov dx,15
 push dx
 mov dx,2
 push dx
 mov dx,0
 push dx
 push word [si+G_LIVES]
 mov dx,9
 push dx
 mov dx,208
 push dx
 push si
 call Number
 pop dx
 push dx
 ; Text(si, 252, 1, LabelHealth, 8, 1)
 mov dx,1
 push dx
 mov dx,8
 push dx
 mov dx,LabelHealth
 push dx
 mov dx,1
 push dx
 mov dx,252
 push dx
 push si
 call Text
 pop dx
 push dx
 ; DrawSprite(si, 252, 7, SpriteEmptyHeart, 0)
 mov dx,0
 push dx
 mov dx,SpriteEmptyHeart
 push dx
 mov dx,7
 push dx
 mov dx,252
 push dx
 push si
 call DrawSprite
 pop dx
 push dx
 ; DrawSprite(si, 264, 7, SpriteEmptyHeart, 0)
 mov dx,0
 push dx
 mov dx,SpriteEmptyHeart
 push dx
 mov dx,7
 push dx
 mov dx,264
 push dx
 push si
 call DrawSprite
 pop dx
 cmp word [si+G_HP],0
 je .done
 push dx
 ; DrawSprite(si, 252, 7, SpriteHeart, 0)
 mov dx,0
 push dx
 mov dx,SpriteHeart
 push dx
 mov dx,7
 push dx
 mov dx,252
 push dx
 push si
 call DrawSprite
 pop dx
 cmp word [si+G_HP],2
 jne .done
 push dx
 ; DrawSprite(si, 264, 7, SpriteHeart, 0)
 mov dx,0
 push dx
 mov dx,SpriteHeart
 push dx
 mov dx,7
 push dx
 mov dx,264
 push dx
 push si
 call DrawSprite
 pop dx
.done:
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
; Render(game*): common scene with state-specific menu overlays.
Render:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 ; DrawWorld(si)
 push si
 call DrawWorld
 mov ax,[si+G_STATE]
 cmp ax,PLAYING
 jne short .skipLongJump1432
 jmp near .done
.skipLongJump1432:
 cmp ax,DYING
 jne short .skipLongJump1434
 jmp near .done
.skipLongJump1434:
 cmp ax,WIN_SEQUENCE
 jne short .skipLongJump1436
 jmp near .done
.skipLongJump1436:
 push dx
 ; FillRect(si, 24, 29, 272, 137, 1)
 mov dx,1
 push dx
 mov dx,137
 push dx
 mov dx,272
 push dx
 mov dx,29
 push dx
 mov dx,24
 push dx
 push si
 call FillRect
 pop dx
 push dx
 ; FillRect(si, 26, 31, 268, 2, 5)
 mov dx,5
 push dx
 mov dx,2
 push dx
 mov dx,268
 push dx
 mov dx,31
 push dx
 mov dx,26
 push dx
 push si
 call FillRect
 pop dx
 push dx
 ; FillRect(si, 26, 162, 268, 2, 5)
 mov dx,5
 push dx
 mov dx,2
 push dx
 mov dx,268
 push dx
 mov dx,162
 push dx
 mov dx,26
 push dx
 push si
 call FillRect
 pop dx
 cmp ax,TITLE
 jne short .skipLongJump1483
 jmp near .title
.skipLongJump1483:
 cmp ax,PAUSED
 jne short .skipLongJump1485
 jmp near .pause
.skipLongJump1485:
 cmp ax,LIFE_LOST
 jne short .skipLongJump1487
 jmp near .life
.skipLongJump1487:
 cmp ax,LEVEL_COMPLETE
 jne short .skipLongJump1489
 jmp near .win
.skipLongJump1489:
 push dx
 ; Text(si, 70, 60, OverText, 9, 3)
 mov dx,3
 push dx
 mov dx,9
 push dx
 mov dx,OverText
 push dx
 mov dx,60
 push dx
 mov dx,70
 push dx
 push si
 call Text
 pop dx
 push dx
 ; Text(si, 76, 96, FinalText, 8, 1)
 mov dx,1
 push dx
 mov dx,8
 push dx
 mov dx,FinalText
 push dx
 mov dx,96
 push dx
 mov dx,76
 push dx
 push si
 call Text
 pop dx
 push dx
 ; Number(si, 164, 94, [si+G_SCORE], [si+G_SCORE+2], 6, 5, 2)
 mov dx,2
 push dx
 mov dx,5
 push dx
 mov dx,6
 push dx
 push word [si+G_SCORE+2]
 push word [si+G_SCORE]
 mov dx,94
 push dx
 mov dx,164
 push dx
 push si
 call Number
 pop dx
 push dx
 ; Text(si, 72, 137, ContinueText, 8, 1)
 mov dx,1
 push dx
 mov dx,8
 push dx
 mov dx,ContinueText
 push dx
 mov dx,137
 push dx
 mov dx,72
 push dx
 push si
 call Text
 pop dx
 jmp .done
.title:
 push dx
 ; Text(si, 50, 44, TitleText, 5, 3)
 mov dx,3
 push dx
 mov dx,5
 push dx
 mov dx,TitleText
 push dx
 mov dx,44
 push dx
 mov dx,50
 push dx
 push si
 call Text
 pop dx
 push dx
 ; Text(si, 82, 65, EngineText, 13, 2)
 mov dx,2
 push dx
 mov dx,13
 push dx
 mov dx,EngineText
 push dx
 mov dx,65
 push dx
 mov dx,82
 push dx
 push si
 call Text
 pop dx
 mov ax,[si+G_MENU]
 mov bx,85
 cmp ax,0
 je .highlight
 mov bx,104
.highlight:
 push dx
 ; FillRect(si, 108, bx, 100, 14, 12)
 mov dx,12
 push dx
 mov dx,14
 push dx
 mov dx,100
 push dx
 push bx
 mov dx,108
 push dx
 push si
 call FillRect
 pop dx
 mov bx,5
 mov dx,8
 cmp word [si+G_MENU],0
 je .startselected
 xchg bx,dx
.startselected:
 push dx
 ; Text(si, 116, 90, StartText, bx, 2)
 mov dx,2
 push dx
 push bx
 mov dx,StartText
 push dx
 mov dx,90
 push dx
 mov dx,116
 push dx
 push si
 call Text
 pop dx
 push cx
 ; Text(si, 116, 109, ExitText, dx, 2)
 mov cx,2
 push cx
 push dx
 mov cx,ExitText
 push cx
 mov cx,109
 push cx
 mov cx,116
 push cx
 push si
 call Text
 pop cx
 push dx
 ; Text(si, 56, 135, ControlText, 8, 1)
 mov dx,1
 push dx
 mov dx,8
 push dx
 mov dx,ControlText
 push dx
 mov dx,135
 push dx
 mov dx,56
 push dx
 push si
 call Text
 pop dx
 push dx
 ; Text(si, 64, 146, ControlText2, 8, 1)
 mov dx,1
 push dx
 mov dx,8
 push dx
 mov dx,ControlText2
 push dx
 mov dx,146
 push dx
 mov dx,64
 push dx
 push si
 call Text
 pop dx
 jmp .done
.pause:
 push dx
 ; Text(si, 88, 72, PauseText, 5, 3)
 mov dx,3
 push dx
 mov dx,5
 push dx
 mov dx,PauseText
 push dx
 mov dx,72
 push dx
 mov dx,88
 push dx
 push si
 call Text
 pop dx
 push dx
 ; Text(si, 76, 111, ResumeText, 8, 1)
 mov dx,1
 push dx
 mov dx,8
 push dx
 mov dx,ResumeText
 push dx
 mov dx,111
 push dx
 mov dx,76
 push dx
 push si
 call Text
 pop dx
 push dx
 ; Text(si, 72, 137, BackText, 8, 1)
 mov dx,1
 push dx
 mov dx,8
 push dx
 mov dx,BackText
 push dx
 mov dx,137
 push dx
 mov dx,72
 push dx
 push si
 call Text
 pop dx
 jmp .done
.life:
 push dx
 ; Text(si, 88, 57, WorldLarge, 8, 2)
 mov dx,2
 push dx
 mov dx,8
 push dx
 mov dx,WorldLarge
 push dx
 mov dx,57
 push dx
 mov dx,88
 push dx
 push si
 call Text
 pop dx
 push dx
 ; DrawSprite(si, 116, 91, SpriteSmallStand, 0)
 mov dx,0
 push dx
 mov dx,SpriteSmallStand
 push dx
 mov dx,91
 push dx
 mov dx,116
 push dx
 push si
 call DrawSprite
 pop dx
 push dx
 ; Number(si, 152, 94, [si+G_LIVES], 0, 2, 5, 3)
 mov dx,3
 push dx
 mov dx,5
 push dx
 mov dx,2
 push dx
 mov dx,0
 push dx
 push word [si+G_LIVES]
 mov dx,94
 push dx
 mov dx,152
 push dx
 push si
 call Number
 pop dx
 push dx
 ; Text(si, 100, 135, LifeText, 8, 1)
 mov dx,1
 push dx
 mov dx,8
 push dx
 mov dx,LifeText
 push dx
 mov dx,135
 push dx
 mov dx,100
 push dx
 push si
 call Text
 pop dx
 jmp .done
.win:
 push dx
 ; Text(si, 48, 49, WinText, 5, 2)
 mov dx,2
 push dx
 mov dx,5
 push dx
 mov dx,WinText
 push dx
 mov dx,49
 push dx
 mov dx,48
 push dx
 push si
 call Text
 pop dx
 push dx
 ; Text(si, 48, 79, TimeBonusText, 8, 1)
 mov dx,1
 push dx
 mov dx,8
 push dx
 mov dx,TimeBonusText
 push dx
 mov dx,79
 push dx
 mov dx,48
 push dx
 push si
 call Text
 pop dx
 push dx
 ; Number(si, 196, 77, [si+G_BONUS], 0, 5, 5, 2)
 mov dx,2
 push dx
 mov dx,5
 push dx
 mov dx,5
 push dx
 mov dx,0
 push dx
 push word [si+G_BONUS]
 mov dx,77
 push dx
 mov dx,196
 push dx
 push si
 call Number
 pop dx
 push dx
 ; Text(si, 48, 104, FinalText, 8, 1)
 mov dx,1
 push dx
 mov dx,8
 push dx
 mov dx,FinalText
 push dx
 mov dx,104
 push dx
 mov dx,48
 push dx
 push si
 call Text
 pop dx
 push dx
 ; Number(si, 196, 102, [si+G_SCORE], [si+G_SCORE+2], 6, 15, 2)
 mov dx,2
 push dx
 mov dx,15
 push dx
 mov dx,6
 push dx
 push word [si+G_SCORE+2]
 push word [si+G_SCORE]
 mov dx,102
 push dx
 mov dx,196
 push dx
 push si
 call Number
 pop dx
 push dx
 ; Text(si, 72, 137, ContinueText, 8, 1)
 mov dx,1
 push dx
 mov dx,8
 push dx
 mov dx,ContinueText
 push dx
 mov dx,137
 push dx
 mov dx,72
 push dx
 push si
 call Text
 pop dx
.done:
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
LabelScore: db 'SCORE',0
LabelCoins: db 'COINS',0
LabelWorld: db 'WORLD',0
LabelTime: db 'TIME',0
LabelLives: db 'LIVES',0
LabelHealth: db 'HEALTH',0
TimesText: db 'X',0
WorldText: db '1-1',0
WorldLarge: db 'WORLD 1-1',0
TitleText: db 'SUPER MARIO',0
EngineText: db 'ENGINE',0
StartText: db 'START GAME',0
ExitText: db 'EXIT',0
ControlText: db 'ARROWS MOVE  SHIFT RUN',0
ControlText2: db 'SPACE JUMP  P PAUSE',0
PauseText: db 'PAUSED',0
ResumeText: db 'PRESS P TO RESUME',0
BackText: db 'ESC RETURNS TO TITLE',0
OverText: db 'GAME OVER',0
FinalText: db 'FINAL SCORE',0
ContinueText: db 'PRESS ENTER FOR TITLE',0
LifeText: db 'LIVES REMAINING',0
WinText: db 'LEVEL COMPLETE',0
TimeBonusText: db 'TIME BONUS',0


; ================================================================
; POSITION, MOVEMENT, COLLISION AND SCORE
; ================================================================
; GetWhole(position*): extended8.8 -> signed whole pixels in AX.
GetWhole:
 push bp
 mov bp,sp
 push cx
 push dx
 push si
 mov si,[bp+4]
 mov ax,[si]
 mov dx,[si+2]
 mov cl,8
 shr ax,cl
 shl dx,cl
 or ax,dx
 pop si
 pop dx
 pop cx
 pop bp
 ret 2
; SetPos(position*,pixel): initialise fraction 0 and sign-extended region.
SetPos:
 push bp
 mov bp,sp
 push ax
 push cx
 push dx
 push si
 mov si,[bp+4]
 mov ax,[bp+6]
 mov dx,ax
 mov cl,8
 shl ax,cl
 sar dx,cl
 mov [si],ax
 mov [si+2],dx
 pop si
 pop dx
 pop cx
 pop ax
 pop bp
 ret 4
; AdvancePos(position*,signed_delta8.8): carry/borrow across the local region.
AdvancePos:
 push bp
 mov bp,sp
 push ax
 push dx
 push si
 mov si,[bp+4]
 mov ax,[bp+6]
 xor dx,dx
 cmp ax,0
 jge .addDelta
 dec dx                 ; negative deltas have FFFFh in the upper word
.addDelta:
 add [si],ax
 adc [si+2],dx   ; carry into the region word when the local position wraps
 pop si
 pop dx
 pop ax
 pop bp
 ret 4
; GetTile(game*,pixel_x,pixel_y): AX tile. World sides solid, vertical outside sky.
GetTile:
 push bp
 mov bp,sp
 push bx
 push cx
 push dx
 push si
 mov si,[bp+4]
 mov ax,[bp+6]
 mov bx,[bp+8]
 cmp ax,0
 jl .wall
 cmp ax,960   ; the level is 60 tiles wide at 16 pixels per tile
 jge .wall
 cmp bx,16
 jl .sky
 cmp bx,192
 jge .sky
 mov cl,4
 shr ax,cl
 shr bx,cl
 mov dx,60
 xchg ax,bx
 mul dx
 add bx,ax
 xor ax,ax
 mov al,[si+bx+G_MAP]   ; BX is the tile index: row times map width plus column
 jmp .done
.wall:
 mov ax,1
 jmp .done
.sky:
 xor ax,ax
.done:
 pop si
 pop dx
 pop cx
 pop bx
 pop bp
 ret 6
; Solid(game*,pixel_x,pixel_y): AX0 for sky/coin/pole, otherwise solid tile code.
Solid:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 ; GetTile(si, [bp+6], [bp+8])
 push word [bp+8]
 push word [bp+6]
 push si
 call GetTile
 cmp ax,11
 je .no
 cmp ax,12
 jne .done
.no:
 xor ax,ax
.done:
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 add sp,2 ; discard saved AX: AX is this procedure's result
 pop bp
 ret 6
; CacheHero(game*): derive whole-pixel draw/collision coordinates.
CacheHero:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 lea ax,[si+G_X]
 ; GetWhole(ax)
 push ax
 call GetWhole
 mov [si+G_HX],ax
 lea ax,[si+G_Y]
 ; GetWhole(ax)
 push ax
 call GetWhole
 mov [si+G_HY],ax
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
; AddScore(game*,low,high): ADD/ADC and unsigned saturation at 999999.
AddScore:
 push bp
 mov bp,sp
 push ax
 push dx
 push si
 mov si,[bp+4]
 mov ax,[bp+6]
 mov dx,[bp+8]
 add [si+G_SCORE],ax
 adc [si+G_SCORE+2],dx   ; include any carry from the low score word
 jc .clamp
 cmp word [si+G_SCORE+2],000Fh
 ja .clamp
 jb .done
 cmp word [si+G_SCORE],423Fh
 jbe .done
.clamp:
 mov word [si+G_SCORE+2],000Fh
 mov word [si+G_SCORE],423Fh
.done:
 pop si
 pop dx
 pop ax
 pop bp
 ret 6
; AddLife(game*): saturating life increment, including chain 1-UP and 100 coins.
AddLife:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 cmp word [si+G_LIVES],99
 jae .done
 inc word [si+G_LIVES]
.done:
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
; AddCoin(game*): count reset at 100; no extra score for the life event itself.
AddCoin:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 inc word [si+G_COINS]
 cmp word [si+G_COINS],100
 jb .done
 mov word [si+G_COINS],0
 ; AddLife(si)
 push si
 call AddLife
.done:
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
; ResetMap(game*): restore 720 bytes from untouched original with REP MOVSB
; Input: BP+4 game pointer. Outputs: working map; all registers preserved
ResetMap:
 push bp
 mov bp,sp
 push cx
 push si
 push di
 push es
 mov si,[bp+4]
 push cs
 pop es
 mov di,si
 add di,G_MAP
 mov si,OriginalMap
 mov cx,MAP_BYTES
 cld
 rep movsb   ; restore the level from the original map bytes
 pop es
 pop di
 pop si
 pop cx
 pop bp
 ret 2

; ResetLevel(game*): restore map/spawns and all life state, preserving score/coins/lives.
ResetLevel:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 push si
 call ResetMap
 mov word [si+G_CAMERA],0
 mov word [si+G_STATE],PLAYING
 mov word [si+G_HP],1
 mov word [si+G_HEIGHT],16
 mov word [si+G_VX],0
 mov word [si+G_VY],0
 mov word [si+G_HX],32
 mov word [si+G_HY],144
 mov word [si+G_GROUNDED],1
 mov word [si+G_FACING],0
 mov word [si+G_INVULN],0
 mov word [si+G_CHAIN],0
 mov word [si+G_TIME],300
 mov word [si+G_PHASE],0
 mov word [si+G_PHASE+2],0
 mov word [si+G_ELAPSED],0
 mov word [si+G_HITX],-1
 mov word [si+G_BONUS],0
 mov word [si+G_POP_TIMER],0
 lea ax,[si+G_X]
 push dx
 ; SetPos(ax, 32)
 mov dx,32
 push dx
 push ax
 call SetPos
 pop dx
 lea ax,[si+G_Y]
 push dx
 ; SetPos(ax, 144)
 mov dx,144
 push dx
 push ax
 call SetPos
 pop dx
 lea di,[si+G_ENEMIES]
 mov cx,ENEMY_COUNT+ITEM_COUNT
.clear:
 push di
 mov bx,ENEMY_BYTES
 xor ax,ax
.zero:
 mov [di],al
 inc di
 dec bx
 jnz .zero
 pop di
 mov word [di+E_STATE],5
 add di,ENEMY_BYTES
 dec cx
 jnz .clear
 lea di,[si+G_ENEMIES]
 mov bx,EnemySpawns
 mov cx,6
.spawn:
 mov ax,[bx]
 mov [di+E_TYPE],ax
 mov word [di+E_STATE],0
 mov word [di+E_DIR],-1
 lea ax,[di+E_X]
 ; SetPos(ax, [bx+2])
 push word [bx+2]
 push ax
 call SetPos
 lea ax,[di+E_Y]
 push dx
 ; SetPos(ax, 144)
 mov dx,144
 push dx
 push ax
 call SetPos
 pop dx
 add bx,4
 add di,ENEMY_BYTES
 dec cx
 jnz .spawn
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
; NewGame(game*): reset totals then reuse the complete life reset.
NewGame:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 mov word [si+G_SCORE],0
 mov word [si+G_SCORE+2],0
 mov word [si+G_COINS],0
 mov word [si+G_LIVES],3
 ; ResetLevel(si)
 push si
 call ResetLevel
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
; UpdateHero(game*): held-key acceleration and signed8.8 gravity, then axis moves.
UpdateHero:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 mov ax,[si+G_HY]
 add ax,[si+G_HEIGHT]
 mov [si+G_PREVIOUS_FEET],ax   ; remember the feet before moving to distinguish stomps from side hits
 mov word [si+G_HITX],-1
 xor bx,bx
 cmp byte [si+G_KEYS+LEFT],0
 je .right
 mov bx,-1
.right:
 cmp byte [si+G_KEYS+RIGHT],0
 je .direction
 cmp bx,0
 je .onlyright
 cmp word [si+G_LAST_DIRECTION],LEFT
 je .direction
.onlyright:
 mov bx,1
.direction:
 mov ax,[si+G_VX]
 cmp bx,0
 je .friction
 mov cx,WALK_ACC
 cmp bx,0
 jg .positive
 mov word [si+G_FACING],1
 cmp ax,0
 jle .negativeacc
 mov cx,BRAKE
.negativeacc:
 sub ax,cx
 jmp .limit
.positive:
 mov word [si+G_FACING],0
 cmp ax,0
 jge .positiveacc
 mov cx,BRAKE
.positiveacc:
 add ax,cx
 jmp .limit
.friction:
 cmp ax,0
 je .limit
 jl .frictionnegative
 sub ax,FRICTION
 jns .limit
 xor ax,ax
 jmp .limit
.frictionnegative:
 add ax,FRICTION
 js .limit
 xor ax,ax
.limit:
 mov cx,WALK_MAX
 cmp byte [si+G_KEYS+SHIFT],0
 je .cap
 mov cx,RUN_MAX
.cap:
 cmp ax,cx
 jle .lower
 mov ax,cx
.lower:
 neg cx
 cmp ax,cx
 jge .store
 mov ax,cx
.store:
 mov [si+G_VX],ax
 cmp byte [si+G_PRESSED+SPACE],0   ; start a jump on a fresh press
 je .cut
 cmp word [si+G_GROUNDED],0
 je .cut
 mov word [si+G_VY],JUMP_SPEED
 mov word [si+G_GROUNDED],0
.cut:
 cmp byte [si+G_KEYS+SPACE],0
 jne .gravity
 cmp word [si+G_VY],JUMP_CUT
 jge .gravity
 mov word [si+G_VY],JUMP_CUT
.gravity:
 mov ax,[si+G_VY]
 add ax,GRAVITY
 cmp ax,FALL_MAX
 jle .vertical
 mov ax,FALL_MAX
.vertical:
 mov [si+G_VY],ax
 ; MoveHeroX(si)
 push si
 call MoveHeroX
 ; MoveHeroY(si)
 push si
 call MoveHeroY
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
; MoveHeroX(game*): integrate fraction then test every whole-pixel step at 3 heights.
MoveHeroX:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 sub sp,6 ; local variables below BP-16
 mov si,[bp+4]
 lea ax,[si+G_X]
 ; AdvancePos(ax, [si+G_VX])
 push word [si+G_VX]
 push ax
 call AdvancePos
 ; GetWhole(ax)
 push ax
 call GetWhole
 mov [bp-18],ax
 mov dx,1
 cmp ax,[si+G_HX]
 jge .sign
 mov dx,-1
.sign:
 mov [bp-20],dx
.loop:
 mov ax,[si+G_HX]
 cmp ax,[bp-18]
 je .done
 add ax,[bp-20]
 cmp ax,[si+G_CAMERA]
 jl .block
 cmp ax,944
 jg .block
 mov [bp-22],ax
 add ax,2
 cmp word [bp-20],0
 jl .side
 add ax,11
.side:
 mov bx,ax
 mov dx,[si+G_HY]
 inc dx
 ; Solid(si, bx, dx)
 push dx
 push bx
 push si
 call Solid
 or ax,ax
 jnz .block
 mov dx,[si+G_HEIGHT]
 shr dx,1
 add dx,[si+G_HY]
 ; Solid(si, bx, dx)
 push dx
 push bx
 push si
 call Solid
 or ax,ax
 jnz .block
 mov dx,[si+G_HY]
 add dx,[si+G_HEIGHT]
 dec dx
 ; Solid(si, bx, dx)
 push dx
 push bx
 push si
 call Solid
 or ax,ax
 jnz .block
 mov ax,[bp-22]
 mov [si+G_HX],ax
 jmp .loop
.block:
 mov word [si+G_VX],0
 lea ax,[si+G_X]
 ; SetPos(ax, [si+G_HX])
 push word [si+G_HX]
 push ax
 call SetPos
.done:
 add sp,6 ; release local variables
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
; MoveHeroY(game*): stepwise feet/head resolution and a stationary support probe.
MoveHeroY:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 sub sp,6 ; local variables below BP-16
 mov si,[bp+4]
 lea ax,[si+G_Y]
 ; AdvancePos(ax, [si+G_VY])
 push word [si+G_VY]
 push ax
 call AdvancePos
 ; GetWhole(ax)
 push ax
 call GetWhole
 mov [bp-18],ax
 mov dx,1
 cmp word [si+G_VY],0
 jge .sign
 mov dx,-1
.sign:
 mov [bp-20],dx
 mov word [si+G_GROUNDED],0
.loop:
 mov dx,[si+G_HY]
 cmp dx,[bp-18]
 je .support
 add dx,[bp-20]
 mov [bp-22],dx
 mov bx,[si+G_HX]
 cmp word [bp-20],0
 jl .head
 add dx,[si+G_HEIGHT]
 dec dx
 add bx,2
 ; Solid(si, bx, dx)
 push dx
 push bx
 push si
 call Solid
 or ax,ax
 jnz .landing
 add bx,11
 ; Solid(si, bx, dx)
 push dx
 push bx
 push si
 call Solid
 or ax,ax
 jnz .landing
 jmp .advance
.head:
 add bx,8
 ; Solid(si, bx, dx)
 push dx
 push bx
 push si
 call Solid
 or ax,ax
 jz .advance
 mov [si+G_HITX],bx
 mov [si+G_HITY],dx
 mov word [si+G_VY],0
 lea ax,[si+G_Y]
 ; SetPos(ax, [si+G_HY])
 push word [si+G_HY]
 push ax
 call SetPos
 jmp .done
.advance:
 mov ax,[bp-22]
 mov [si+G_HY],ax
 jmp .loop
.landing:
 mov word [si+G_VY],0
 mov word [si+G_GROUNDED],1
 mov word [si+G_CHAIN],0
 lea ax,[si+G_Y]
 ; SetPos(ax, [si+G_HY])
 push word [si+G_HY]
 push ax
 call SetPos
 jmp .done
.support:
 cmp word [si+G_VY],0
 jl .done
 mov bx,[si+G_HX]
 add bx,2
 mov dx,[si+G_HY]
 add dx,[si+G_HEIGHT]
 ; Solid(si, bx, dx)
 push dx
 push bx
 push si
 call Solid
 or ax,ax
 jnz .landing
 add bx,11
 ; Solid(si, bx, dx)
 push dx
 push bx
 push si
 call Solid
 or ax,ax
 jnz .landing
.done:
 add sp,6 ; release local variables
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
; UpdateCamera(game*): monotonic follow after 160, clamp 640 and screen-left wall.
UpdateCamera:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 mov ax,[si+G_HX]
 sub ax,160
 cmp ax,[si+G_CAMERA]
 jle .wall
 cmp ax,640
 jle .set
 mov ax,640
.set:
 mov [si+G_CAMERA],ax
.wall:
 mov ax,[si+G_HX]
 cmp ax,[si+G_CAMERA]
 jge .done
 mov ax,[si+G_CAMERA]
 mov [si+G_HX],ax
 mov word [si+G_VX],0
 lea bx,[si+G_X]
 ; SetPos(bx, ax)
 push ax
 push bx
 call SetPos
.done:
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
; UpdateClock(game*): one stock PIT period per frame, retaining fractional seconds.
UpdateClock:
 push bp
 mov bp,sp
 push si
 mov si,[bp+4]
 inc word [si+G_PHASE+2] ; one timer tick adds 65,536 input-clock pulses
 cmp word [si+G_PHASE+2],12h
 jb .invuln
 ja .second
 cmp word [si+G_PHASE],34DEh   ; one second is 0012:34DEh input-clock pulses (high:low)
 jb .invuln
.second:
 sub word [si+G_PHASE],34DEh
 sbb word [si+G_PHASE+2],12h
 cmp word [si+G_TIME],0
 je .invuln
 dec word [si+G_TIME]
.invuln:
 cmp word [si+G_INVULN],0
 je .done
 dec word [si+G_INVULN]
.done:
 pop si
 pop bp
 ret 2
EnemySpawns: dw 1,144, 1,256, 1,400, 1,672, 2,512, 2,704


; ================================================================
; ENEMIES, BLOCKS AND ITEMS
; ================================================================
; RectOverlap(game*,x 1,y 1,w 1,h 1,x 2,y 2,w 2,h 2): AX1 for half-open AABB overlap.
RectOverlap:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 mov ax,[bp+6]
 add ax,[bp+10]
 cmp ax,[bp+14]
 jle .no
 mov ax,[bp+14]
 add ax,[bp+18]
 cmp ax,[bp+6]
 jle .no
 mov ax,[bp+8]
 add ax,[bp+12]
 cmp ax,[bp+16]
 jle .no
 mov ax,[bp+16]
 add ax,[bp+20]
 cmp ax,[bp+8]
 jle .no
 mov ax,1
 jmp .done
.no:
 xor ax,ax
.done:
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 add sp,2 ; discard saved AX: AX is this procedure's result
 pop bp
 ret 18
; HeroOverlap(game*,entity*): AX boolean for centred 12 px hero body vs 16 px entity.
HeroOverlap:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 sub sp,4 ; local variables below BP-16
 mov si,[bp+4]
 mov di,[bp+6]
 lea ax,[di+E_X]
 ; GetWhole(ax)
 push ax
 call GetWhole
 mov [bp-18],ax
 lea ax,[di+E_Y]
 ; GetWhole(ax)
 push ax
 call GetWhole
 mov bx,[si+G_HX]
 add bx,2
 push dx
 ; RectOverlap(si, bx, [si+G_HY], 12, [si+G_HEIGHT], [bp-18], ax, 16, 16)
 mov dx,16
 push dx
 mov dx,16
 push dx
 push ax
 push word [bp-18]
 push word [si+G_HEIGHT]
 mov dx,12
 push dx
 push word [si+G_HY]
 push bx
 push si
 call RectOverlap
 pop dx
 add sp,4 ; release local variables
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 add sp,2 ; discard saved AX: AX is this procedure's result
 pop bp
 ret 4
; MoveEntity(game*,entity*): walking/falling 16x 16 entity; no hidden global arguments.
MoveEntity:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 sub sp,10 ; local variables below BP-16
 mov si,[bp+4]
 mov di,[bp+6]
 lea ax,[di+E_X]
 ; GetWhole(ax)
 push ax
 call GetWhole
 mov [bp-18],ax
 lea ax,[di+E_Y]
 ; GetWhole(ax)
 push ax
 call GetWhole
 mov [bp-20],ax
 ; Walking Koopas turn before stepping beyond support.
 cmp word [di+E_TYPE],2
 jne .integrate
 cmp word [di+E_STATE],1
 jne .integrate
 mov bx,[bp-18]
 cmp word [di+E_DIR],0
 jl .leftedge
 add bx,16
 jmp .ledge
.leftedge:
 dec bx
.ledge:
 mov dx,[bp-20]
 add dx,16
 ; Solid(si, bx, dx)
 push dx
 push bx
 push si
 call Solid
 or ax,ax
 jnz .integrate
 neg word [di+E_DIR]
 neg word [di+E_VX]
.integrate:
 lea ax,[di+E_X]
 ; AdvancePos(ax, [di+E_VX])
 push word [di+E_VX]
 push ax
 call AdvancePos
 ; GetWhole(ax)
 push ax
 call GetWhole
 mov [bp-22],ax
 mov word [bp-26],1
 cmp ax,[bp-18]
 jge .xloop
 mov word [bp-26],-1
.xloop:
 mov bx,[bp-18]
 cmp bx,[bp-22]
 je .gravity
 add bx,[bp-26]
 mov [bp-24],bx
 cmp word [bp-26],0
 jl .xprobe
 add bx,15
.xprobe:
 mov dx,[bp-20]
 inc dx
 ; Solid(si, bx, dx)
 push dx
 push bx
 push si
 call Solid
 or ax,ax
 jnz .wall
 add dx,13
 ; Solid(si, bx, dx)
 push dx
 push bx
 push si
 call Solid
 or ax,ax
 jnz .wall
 mov ax,[bp-24]
 mov [bp-18],ax
 jmp .xloop
.wall:
 neg word [di+E_DIR]
 neg word [di+E_VX]
 lea ax,[di+E_X]
 ; SetPos(ax, [bp-18])
 push word [bp-18]
 push ax
 call SetPos
.gravity:
 mov ax,[di+E_VY]
 add ax,GRAVITY
 cmp ax,FALL_MAX
 jle .vy
 mov ax,FALL_MAX
.vy:
 mov [di+E_VY],ax
 lea ax,[di+E_Y]
 ; AdvancePos(ax, [di+E_VY])
 push word [di+E_VY]
 push ax
 call AdvancePos
 ; GetWhole(ax)
 push ax
 call GetWhole
 mov [bp-22],ax
.yloop:
 mov dx,[bp-20]
 cmp dx,[bp-22]
 jge .support
 inc dx
 mov [bp-24],dx
 add dx,15
 mov bx,[bp-18]
 inc bx
 ; Solid(si, bx, dx)
 push dx
 push bx
 push si
 call Solid
 or ax,ax
 jnz .floor
 add bx,13
 ; Solid(si, bx, dx)
 push dx
 push bx
 push si
 call Solid
 or ax,ax
 jnz .floor
 mov ax,[bp-24]
 mov [bp-20],ax
 jmp .yloop
.support:
 mov dx,[bp-20]
 add dx,16
 mov bx,[bp-18]
 inc bx
 ; Solid(si, bx, dx)
 push dx
 push bx
 push si
 call Solid
 or ax,ax
 jnz .floor
 add bx,13
 ; Solid(si, bx, dx)
 push dx
 push bx
 push si
 call Solid
 or ax,ax
 jz .removal
.floor:
 mov word [di+E_VY],0
 lea ax,[di+E_Y]
 ; SetPos(ax, [bp-20])
 push word [bp-20]
 push ax
 call SetPos
.removal:
 cmp word [bp-20],192
 jge .remove
 mov ax,[si+G_CAMERA]
 sub ax,32
 cmp word [di+E_TYPE],3
 jne .lefttest
 add ax,16
.lefttest:
 cmp [bp-18],ax
 jge .done
.remove:
 mov word [di+E_STATE],5
.done:
 add sp,10 ; release local variables
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 4
; UpdateEntities(game*): activate within 16 px, update live records and flat timers.
UpdateEntities:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 lea di,[si+G_ENEMIES]
 mov cx,ENEMY_COUNT
.loop:
 cmp word [di+E_STATE],5
 je .next
 cmp word [di+E_STATE],2
 jne .active
 dec word [di+E_TIMER]
 jnz .next
 mov word [di+E_STATE],5
 jmp .next
.active:
 cmp word [di+E_STATE],0
 jne .speed
 lea ax,[di+E_X]
 ; GetWhole(ax)
 push ax
 call GetWhole
 mov bx,[si+G_CAMERA]
 add bx,336
 cmp ax,bx
 jg .next
 mov word [di+E_STATE],1
.speed:
 mov ax,GOOMBA_SPEED
 cmp word [di+E_TYPE],1
 je .direction
 mov ax,KOOPA_SPEED
 cmp word [di+E_STATE],3
 jne .sliding
 xor ax,ax
 jmp .direction
.sliding:
 cmp word [di+E_STATE],4
 jne .direction
 mov ax,SHELL_SPEED
.direction:
 cmp word [di+E_DIR],0
 jge .set
 neg ax
.set:
 mov [di+E_VX],ax
 cmp word [di+E_GRACE],0
 je .move
 dec word [di+E_GRACE]
.move:
 ; MoveEntity(si, di)
 push di
 push si
 call MoveEntity
.next:
 add di,ENEMY_BYTES
 dec cx
 jnz .loop
 ; EnemyContacts(si)
 push si
 call EnemyContacts
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
; EnemyContacts(game*): shell kills and walking enemy reversals.
EnemyContacts:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 sub sp,8 ; local variables below BP-16
 mov si,[bp+4]
 lea di,[si+G_ENEMIES]
 mov word [bp-18],ENEMY_COUNT
.outer:
 cmp word [di+E_STATE],1
 je .scan
 cmp word [di+E_STATE],4
 je short .skipLongJump3134
 jmp near .nextouter
.skipLongJump3134:
.scan:
 lea bx,[si+G_ENEMIES]
 mov word [bp-20],ENEMY_COUNT
.inner:
 cmp bx,di
 jne short .skipLongJump3140
 jmp near .nextinner
.skipLongJump3140:
 cmp word [bx+E_STATE],0
 jne short .skipLongJump3142
 jmp near .nextinner
.skipLongJump3142:
 cmp word [bx+E_STATE],2
 jne short .skipLongJump3144
 jmp near .nextinner
.skipLongJump3144:
 cmp word [bx+E_STATE],5
 jne short .skipLongJump3146
 jmp near .nextinner
.skipLongJump3146:
 lea ax,[di+E_X]
 ; GetWhole(ax)
 push ax
 call GetWhole
 mov [bp-22],ax
 lea ax,[di+E_Y]
 ; GetWhole(ax)
 push ax
 call GetWhole
 mov [bp-24],ax
 lea ax,[bx+E_X]
 ; GetWhole(ax)
 push ax
 call GetWhole
 mov dx,ax
 lea ax,[bx+E_Y]
 ; GetWhole(ax)
 push ax
 call GetWhole
 push cx
 ; RectOverlap(si, [bp-22], [bp-24], 16, 16, dx, ax, 16, 16)
 mov cx,16
 push cx
 mov cx,16
 push cx
 push ax
 push dx
 mov cx,16
 push cx
 mov cx,16
 push cx
 push word [bp-24]
 push word [bp-22]
 push si
 call RectOverlap
 pop cx
 or ax,ax
 jz .nextinner
 cmp word [di+E_STATE],4
 jne .turn
 mov word [bx+E_STATE],5
 push dx
 ; AddScore(si, 500, 0)
 mov dx,0
 push dx
 mov dx,500
 push dx
 push si
 call AddScore
 pop dx
 jmp .nextinner
.turn:
 cmp word [bx+E_STATE],1
 jne .nextinner
 ; Turn away according to relative centres, so persistent overlap does not toggle.
 lea ax,[bx+E_X]
 ; GetWhole(ax)
 push ax
 call GetWhole
 cmp [bp-22],ax
 jl .left
 mov word [di+E_DIR],1
 mov word [bx+E_DIR],-1
 jmp .nextinner
.left:
 mov word [di+E_DIR],-1
 mov word [bx+E_DIR],1
.nextinner:
 add bx,ENEMY_BYTES
 dec word [bp-20]
 jz short .skipLongJump3217
 jmp near .inner
.skipLongJump3217:
.nextouter:
 add di,ENEMY_BYTES
 dec word [bp-18]
 jz short .skipLongJump3221
 jmp near .outer
.skipLongJump3221:
 add sp,8 ; release local variables
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
; StompAward(game*): word-table score for first 10; each later stomp gives 1 life.
StompAward:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 cmp word [si+G_CHAIN],11
 jae .life
 inc word [si+G_CHAIN]
 mov bx,[si+G_CHAIN]
 cmp bx,11
 jb .points
.life:
 ; AddLife(si)
 push si
 call AddLife
 jmp .done
.points:
 dec bx
 shl bx,1
 mov ax,[StompPoints+bx]
 push dx
 ; AddScore(si, ax, 0)
 mov dx,0
 push dx
 push ax
 push si
 call AddScore
 pop dx
.done:
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
; ApplyDamage(game*): Super shrinks feet-fixed; Small enters death once.
ApplyDamage:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 cmp word [si+G_INVULN],0
 jne .done
 cmp word [si+G_HP],2
 jne .die
 mov word [si+G_HP],1
 mov word [si+G_HEIGHT],16
 add word [si+G_HY],16
 lea ax,[si+G_Y]
 ; SetPos(ax, [si+G_HY])
 push word [si+G_HY]
 push ax
 call SetPos
 mov word [si+G_INVULN],36
 jmp .done
.die:
 push dx
 ; BeginDeath(si, 0)
 mov dx,0
 push dx
 push si
 call BeginDeath
 pop dx
.done:
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
; ResolveEntities(game*): state-specific hero contacts, previous-feet stomp test.
ResolveEntities:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 sub sp,4 ; local variables below BP-16
 mov si,[bp+4]
 lea di,[si+G_ENEMIES]
 mov cx,ENEMY_COUNT
.loop:
 cmp word [si+G_STATE],PLAYING
 je short .skipLongJump3344
 jmp near .done
.skipLongJump3344:
 cmp word [di+E_STATE],0
 jne short .skipLongJump3346
 jmp near .next
.skipLongJump3346:
 cmp word [di+E_STATE],2
 jne short .skipLongJump3348
 jmp near .next
.skipLongJump3348:
 cmp word [di+E_STATE],5
 jne short .skipLongJump3350
 jmp near .next
.skipLongJump3350:
 cmp word [di+E_GRACE],0
 je short .skipLongJump3352
 jmp near .next
.skipLongJump3352:
 ; HeroOverlap(si, di)
 push di
 push si
 call HeroOverlap
 or ax,ax
 jnz short .skipLongJump3358
 jmp near .next
.skipLongJump3358:
 cmp word [di+E_STATE],3
 je .kick
 cmp word [si+G_VY],0
 jle .hurt
 lea ax,[di+E_Y]
 ; GetWhole(ax)
 push ax
 call GetWhole
 mov [bp-18],ax
 add ax,8
 cmp [si+G_PREVIOUS_FEET],ax
 jg .hurt
 ; StompAward(si)
 push si
 call StompAward
 cmp word [di+E_TYPE],1
 jne .shell
 mov word [di+E_STATE],2
 mov word [di+E_TIMER],18
 jmp .bounce
.shell:
 mov word [di+E_STATE],3
 mov word [di+E_VX],0
.bounce:
 mov ax,[bp-18]
 sub ax,[si+G_HEIGHT]
 mov [si+G_HY],ax
 lea bx,[si+G_Y]
 ; SetPos(bx, ax)
 push ax
 push bx
 call SetPos
 mov ax,BOUNCE_SPEED
 cmp byte [si+G_KEYS+SPACE],0
 je .bounceset
 mov ax,HELD_BOUNCE
.bounceset:
 mov [si+G_VY],ax
 mov word [si+G_GROUNDED],0
 jmp .next
.hurt:
 ; ApplyDamage(si)
 push si
 call ApplyDamage
 jmp .next
.kick:
 mov word [di+E_STATE],4
 mov word [di+E_GRACE],8
 mov word [di+E_DIR],1
 lea ax,[di+E_X]
 ; GetWhole(ax)
 push ax
 call GetWhole
 cmp [si+G_HX],ax
 jl .kickscore
 mov word [di+E_DIR],-1
.kickscore:
 push dx
 ; AddScore(si, 400, 0)
 mov dx,0
 push dx
 mov dx,400
 push dx
 push si
 call AddScore
 pop dx
.next:
 add di,ENEMY_BYTES
 dec cx
 jz short .skipLongJump3428
 jmp near .loop
.skipLongJump3428:
.done:
 add sp,4 ; release local variables
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
; TriggerBlock(game*,head_x,head_y): mutate only working map and award once.
TriggerBlock:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 sub sp,6 ; local variables below BP-16
 mov si,[bp+4]
 mov ax,[bp+6]
 mov dx,[bp+8]
 ; GetTile(si, ax, dx)
 push dx
 push ax
 push si
 call GetTile
 mov [bp-18],ax
 mov ax,[bp+8]
 mov cl,4
 shr ax,cl
 mov dx,60
 mul dx
 mov bx,[bp+6]
 shr bx,cl
 add bx,ax
 cmp bx,MAP_BYTES
 jb short .skipLongJump3472
 jmp near .done
.skipLongJump3472:
 cmp word [bp-18],2
 jne short .skipLongJump3474
 jmp near .brick
.skipLongJump3474:
 cmp word [bp-18],3
 je .coin
 cmp word [bp-18],4
 je short .skipLongJump3478
 jmp near .done
.skipLongJump3478:
 mov byte [si+bx+G_MAP],5
 lea di,[si+G_ITEMS]
 mov cx,ITEM_COUNT
.slot:
 cmp word [di+E_STATE],5
 je .spawn
 add di,ENEMY_BYTES
 dec cx
 jnz .slot
 jmp .done
.spawn:
 mov word [di+E_TYPE],3
 mov word [di+E_STATE],1
 mov word [di+E_DIR],1
 mov word [di+E_VX],MUSHROOM_SPEED
 mov word [di+E_VY],0
 mov ax,[bp+6]
 and ax,0FFF0h
 lea dx,[di+E_X]
 ; SetPos(dx, ax)
 push ax
 push dx
 call SetPos
 mov ax,[bp+8]
 and ax,0FFF0h
 sub ax,16
 lea dx,[di+E_Y]
 ; SetPos(dx, ax)
 push ax
 push dx
 call SetPos
 jmp .done
.coin:
 mov byte [si+bx+G_MAP],5
 push dx
 ; AddScore(si, 200, 0)
 mov dx,0
 push dx
 mov dx,200
 push dx
 push si
 call AddScore
 pop dx
 ; AddCoin(si)
 push si
 call AddCoin
 mov ax,[bp+6]
 and ax,0FFF0h
 mov [si+G_POP_X],ax
 mov ax,[bp+8]
 and ax,0FFF0h
 sub ax,16
 mov [si+G_POP_Y],ax
 mov word [si+G_POP_TIMER],8
 jmp .done
.brick:
 cmp word [si+G_HP],2
 jne .done
 mov byte [si+bx+G_MAP],0
 push dx
 ; AddScore(si, 50, 0)
 mov dx,0
 push dx
 mov dx,50
 push dx
 push si
 call AddScore
 pop dx
.done:
 add sp,6 ; release local variables
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 6
; UpdateItems(game*): queued block event, coin overlap and moving mushrooms.
UpdateItems:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 sub sp,8 ; local variables below BP-16
 mov si,[bp+4]
 cmp word [si+G_POP_TIMER],0
 je .block
 dec word [si+G_POP_TIMER]
 sub word [si+G_POP_Y],2
.block:
 cmp word [si+G_HITX],-1
 je .coins
 ; TriggerBlock(si, [si+G_HITX], [si+G_HITY])
 push word [si+G_HITY]
 push word [si+G_HITX]
 push si
 call TriggerBlock
 mov word [si+G_HITX],-1
.coins:
 mov ax,[si+G_HY]
 mov cl,4
 sar ax,cl
 mov [bp-18],ax
 mov ax,[si+G_HY]
 add ax,[si+G_HEIGHT]
 dec ax
 sar ax,cl
 mov [bp-20],ax
.row:
 mov ax,[si+G_HX]
 add ax,2
 mov cl,4
 shr ax,cl
 mov [bp-22],ax
 mov ax,[si+G_HX]
 add ax,13
 shr ax,cl
 mov [bp-24],ax
.col:
 mov bx,[bp-22]
 mov dx,[bp-18]
 mov cl,4
 shl bx,cl
 shl dx,cl
 ; GetTile(si, bx, dx)
 push dx
 push bx
 push si
 call GetTile
 cmp ax,11
 jne .nextcol
 mov ax,[bp-18]
 mov dx,60
 mul dx
 add ax,[bp-22]
 mov bx,ax
 mov byte [si+bx+G_MAP],0
 push dx
 ; AddScore(si, 200, 0)
 mov dx,0
 push dx
 mov dx,200
 push dx
 push si
 call AddScore
 pop dx
 ; AddCoin(si)
 push si
 call AddCoin
.nextcol:
 inc word [bp-22]
 mov ax,[bp-22]
 cmp ax,[bp-24]
 jle .col
 inc word [bp-18]
 mov ax,[bp-18]
 cmp ax,[bp-20]
 jle .row
 lea di,[si+G_ITEMS]
 mov cx,ITEM_COUNT
.item:
 cmp word [di+E_STATE],1
 jne .nextitem
 ; MoveEntity(si, di)
 push di
 push si
 call MoveEntity
 cmp word [di+E_STATE],5
 je .nextitem
 ; HeroOverlap(si, di)
 push di
 push si
 call HeroOverlap
 or ax,ax
 jz .nextitem
 mov word [di+E_STATE],5
 push dx
 ; AddScore(si, 1000, 0)
 mov dx,0
 push dx
 mov dx,1000
 push dx
 push si
 call AddScore
 pop dx
 cmp word [si+G_HP],2
 je .nextitem
 mov word [si+G_HP],2
 mov word [si+G_HEIGHT],32
 sub word [si+G_HY],16
 lea ax,[si+G_Y]
 ; SetPos(ax, [si+G_HY])
 push word [si+G_HY]
 push ax
 call SetPos
.nextitem:
 add di,ENEMY_BYTES
 dec cx
 jnz .item
 add sp,8 ; release local variables
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
StompPoints: dw 100,200,400,500,800,1000,2000,4000,5000,8000


; ================================================================
; GAME STATES, DEATH AND WIN
; ================================================================
; Dispatch(game*): validate state, index jump table and call one state procedure.
Dispatch:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 cmp word [si+G_STATE],PAUSED
 je .index
 inc word [si+G_FRAME]
.index:
 mov bx,[si+G_STATE]
 cmp bx,EXIT
 jbe .valid
 mov word [si+G_STATE],EXIT
 mov bx,EXIT
.valid:
 shl bx,1
 push si
 call word [StateTable+bx]   ; BX selects a word containing the state routine address
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
StateTable: dw StateTitle,StatePlaying,StatePaused,StateDying,StateLifeLost,StateWin,StateComplete,StateGameOver,StateExit
; StateTitle(game*): Up/Down select, Enter starts/exits, Esc exits.
StateTitle:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 cmp byte [si+G_PRESSED+ESCAPE],0
 je .menu
 mov word [si+G_STATE],EXIT
 jmp .done
.menu:
 mov al,[si+G_PRESSED+UP]
 or al,[si+G_PRESSED+DOWN]
 jz .enter
 xor word [si+G_MENU],1
.enter:
 cmp byte [si+G_PRESSED+KEY_ENTER],0
 je .done
 cmp word [si+G_MENU],0
 je .start
 mov word [si+G_STATE],EXIT
 jmp .done
.start:
 ; NewGame(si)
 push si
 call NewGame
.done:
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
; StatePlaying(game*): exactly one fixed simulation tick in the manual's order.
StatePlaying:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 cmp byte [si+G_PRESSED+ESCAPE],0
 je .pause
 mov word [si+G_STATE],TITLE
 jmp .done
.pause:
 cmp byte [si+G_PRESSED+PAUSEKEY],0
 je .update
 mov word [si+G_STATE],PAUSED
 jmp .done
.update:
 ; DebugKeys(si)
 push si
 call DebugKeys
 cmp word [si+G_STATE],PLAYING
 jne .done
 ; UpdateHero(si)
 push si
 call UpdateHero
 ; UpdateEntities(si)
 push si
 call UpdateEntities
 ; ResolveEntities(si)
 push si
 call ResolveEntities
 cmp word [si+G_STATE],PLAYING
 jne .done
 ; UpdateItems(si)
 push si
 call UpdateItems
 ; UpdateClock(si)
 push si
 call UpdateClock
 cmp word [si+G_HY],192
 jl .time
 push dx
 ; BeginDeath(si, 1)
 mov dx,1
 push dx
 push si
 call BeginDeath
 pop dx
 jmp .camera
.time:
 cmp word [si+G_TIME],0
 jne .flag
 push dx
 ; BeginDeath(si, 0)
 mov dx,0
 push dx
 push si
 call BeginDeath
 pop dx
 jmp .camera
.flag:
 mov ax,[si+G_HX]
 add ax,14
 cmp ax,848
 jle .camera
 cmp word [si+G_HX],864
 jge .camera
 cmp word [si+G_HY],144
 jge .camera
 mov ax,[si+G_HY]
 add ax,[si+G_HEIGHT]
 cmp ax,32
 jle .camera
 ; BeginWin(si)
 push si
 call BeginWin
.camera:
 ; UpdateCamera(si)
 push si
 call UpdateCamera
.done:
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
; StatePaused(game*): preserve gameplay/timers; Esc back, P resume.
StatePaused:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 cmp byte [si+G_PRESSED+ESCAPE],0
 je .resume
 mov word [si+G_STATE],TITLE
 jmp .done
.resume:
 cmp byte [si+G_PRESSED+PAUSEKEY],0
 je .done
 mov word [si+G_STATE],PLAYING
.done:
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
; BeginDeath(game*,pit_flag): idempotent transition, pit skips upward hop.
BeginDeath:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 cmp word [si+G_STATE],PLAYING
 jne .done
 mov word [si+G_STATE],DYING
 mov word [si+G_HP],0
 mov word [si+G_ELAPSED],0
 mov word [si+G_GROUNDED],0
 mov word [si+G_INVULN],0
 cmp word [bp+6],0
 jne .done
 mov word [si+G_VY],-2048
.done:
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 4
; StateDying(game*): no world updates; animate ballistic rise/fall, then debit once.
StateDying:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 inc word [si+G_ELAPSED]
 add word [si+G_VY],GRAVITY
 lea ax,[si+G_Y]
 ; AdvancePos(ax, [si+G_VY])
 push word [si+G_VY]
 push ax
 call AdvancePos
 ; CacheHero(si)
 push si
 call CacheHero
 cmp word [si+G_ELAPSED],27
 jb .done
 cmp word [si+G_HY],200
 jl .done
 dec word [si+G_LIVES]
 mov word [si+G_ELAPSED],0
 mov word [si+G_STATE],LIFE_LOST
 cmp word [si+G_LIVES],0
 jne .done
 mov word [si+G_STATE],GAME_OVER
.done:
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
; StateLifeLost(game*): approximately 2 seconds then full life reset.
StateLifeLost:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 inc word [si+G_ELAPSED]
 cmp word [si+G_ELAPSED],36
 jb .done
 ; ResetLevel(si)
 push si
 call ResetLevel
.done:
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
; BeginWin(game*): classify feet row, add flag points once, freeze gameplay/time.
BeginWin:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 cmp word [si+G_STATE],PLAYING
 jne .done
 mov word [si+G_STATE],WIN_SEQUENCE
 mov word [si+G_ELAPSED],0
 mov ax,[si+G_HY]
 mov [si+G_WIN_START],ax
 add ax,[si+G_HEIGHT]
 dec ax
 mov cl,4
 sar ax,cl
 mov bx,5000
 cmp ax,3
 jle .points
 mov bx,2000
 cmp ax,4
 je .points
 mov bx,800
 cmp ax,5
 je .points
 mov bx,400
 cmp ax,7
 jle .points
 mov bx,100
.points:
 mov [si+G_POLE_POINTS],bx
 push dx
 ; AddScore(si, bx, 0)
 mov dx,0
 push dx
 push bx
 push si
 call AddScore
 pop dx
 mov word [si+G_HX],842
 lea ax,[si+G_X]
 push dx
 ; SetPos(ax, 842)
 mov dx,842
 push dx
 push ax
 call SetPos
 pop dx
.done:
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
; StateWin(game*):18 tick slide,18 tick disappearance, one-time remaining-time bonus.
StateWin:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 inc word [si+G_ELAPSED]
 cmp word [si+G_ELAPSED],18
 ja .walk
 mov ax,144
 sub ax,[si+G_HEIGHT]
 sub ax,[si+G_WIN_START]
 imul word [si+G_ELAPSED]
 mov bx,18
 idiv bx
 add ax,[si+G_WIN_START]
 mov [si+G_HY],ax
 lea bx,[si+G_Y]
 ; SetPos(bx, ax)
 push ax
 push bx
 call SetPos
 jmp .done
.walk:
 cmp word [si+G_ELAPSED],36
 jb .done
 mov word [si+G_STATE],LEVEL_COMPLETE
 mov ax,[si+G_TIME]
 mov bx,50
 mul bx
 mov [si+G_BONUS],ax
 ; AddScore(si, ax, dx)
 push dx
 push ax
 push si
 call AddScore
.done:
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2
; StateComplete(game): Enter returns to the title after the win screen.
StateComplete:
 push bp
 mov bp,sp
 push si
 mov si,[bp+4]
 cmp byte [si+G_PRESSED+KEY_ENTER],0
 je .done
 mov word [si+G_STATE],TITLE
.done:
 pop si
 pop bp
 ret 2
; StateGameOver(game): wait for Enter before returning to the title.
StateGameOver:
 push bp
 mov bp,sp
 push si
 mov si,[bp+4]
 cmp byte [si+G_PRESSED+KEY_ENTER],0
 je .done
 mov word [si+G_STATE],TITLE
.done:
 pop si
 pop bp
 ret 2
; StateExit(game): the main loop sees EXIT and handles cleanup.
StateExit:
 ret 2
; DebugKeys(game*): disclosed F-key fixtures for otherwise difficult demo checks.
; F1 time 5,F2 coins 99,F3 Super,F4 death,F5 lowflag,F6 highflag,F7 shell,F9 coin.
DebugKeys:
 push bp
 mov bp,sp
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push es
 push ds
 mov si,[bp+4]
 cmp byte [si+G_PRESSED+3Bh],0
 je .f2
 mov word [si+G_TIME],5
 mov word [si+G_PHASE],0
 mov word [si+G_PHASE+2],0
.f2:
 cmp byte [si+G_PRESSED+3Ch],0
 je .f3
 mov word [si+G_COINS],99
.f3:
 cmp byte [si+G_PRESSED+3Dh],0
 je .f4
 cmp word [si+G_HP],2
 je .f4
 mov word [si+G_HP],2
 mov word [si+G_HEIGHT],32
 sub word [si+G_HY],16
 lea ax,[si+G_Y]
 ; SetPos(ax, [si+G_HY])
 push word [si+G_HY]
 push ax
 call SetPos
.f4:
 cmp byte [si+G_PRESSED+3Eh],0
 je .f5
 push dx
 ; BeginDeath(si, 0)
 mov dx,0
 push dx
 push si
 call BeginDeath
 pop dx
.f5:
 mov bx,128
 cmp byte [si+G_PRESSED+3Fh],0
 jne .warp
 mov bx,24
 cmp byte [si+G_PRESSED+40h],0
 je .f7
.warp:
 mov word [si+G_HX],848
 mov [si+G_HY],bx
 mov word [si+G_VX],0
 mov word [si+G_VY],0
 mov word [si+G_GROUNDED],0
 lea ax,[si+G_X]
 push dx
 ; SetPos(ax, 848)
 mov dx,848
 push dx
 push ax
 call SetPos
 pop dx
 lea ax,[si+G_Y]
 ; SetPos(ax, bx)
 push bx
 push ax
 call SetPos
.f7:
 cmp byte [si+G_PRESSED+41h],0
 je .f9
 lea di,[si+G_ENEMIES]
 mov word [di+E_TYPE],2
 mov word [di+E_STATE],3
 mov word [di+E_VX],0
 mov word [di+E_VY],0
 mov word [di+E_GRACE],0
 mov ax,[si+G_HX]
 add ax,8
 lea bx,[di+E_X]
 ; SetPos(bx, ax)
 push ax
 push bx
 call SetPos
 mov ax,[si+G_HY]
 add ax,[si+G_HEIGHT]
 sub ax,16
 lea bx,[di+E_Y]
 ; SetPos(bx, ax)
 push ax
 push bx
 call SetPos
.f9:
 cmp byte [si+G_PRESSED+43h],0
 je .done
 ; AddCoin(si)
 push si
 call AddCoin
 push dx
 ; AddScore(si, 200, 0)
 mov dx,0
 push dx
 mov dx,200
 push dx
 push si
 call AddScore
 pop dx
.done:
 pop ds
 pop es
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 pop bp
 ret 2


; ================================================================
; ORIGINAL PIXEL ART, FONT AND LEVEL MAP
; ================================================================
SpriteSmallStand:
 dw 16,16
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,9,9,9,9,9,9,9,9,0,0,0,0
 db 0,0,0,0,9,9,9,9,9,9,9,9,0,0,0,0
 db 0,0,0,9,9,9,9,9,9,9,9,9,9,9,0,0
 db 0,0,0,9,9,9,9,9,9,9,9,9,9,9,0,0
 db 0,0,0,10,10,10,11,11,11,1,1,11,0,0,0,0
 db 0,0,0,10,10,10,11,11,11,1,1,11,0,0,0,0
 db 0,0,0,10,10,10,11,11,11,11,11,11,0,0,0,0
 db 0,0,0,0,0,11,11,11,11,11,11,11,0,0,0,0
 db 0,0,0,0,12,13,13,12,12,12,13,13,0,0,0,0
 db 0,0,0,11,11,13,13,12,12,12,13,13,11,11,0,0
 db 0,0,0,11,11,13,13,12,12,12,13,13,11,11,0,0
 db 0,0,0,11,11,13,13,13,0,13,13,13,11,11,0,0
 db 0,0,0,0,0,13,13,13,0,13,13,13,0,0,0,0
 db 0,0,0,0,1,1,1,1,0,1,1,1,1,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
SpriteSmallRun:
 dw 16,16
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,9,9,9,9,9,9,9,9,0,0,0,0
 db 0,0,0,0,9,9,9,9,9,9,9,9,0,0,0,0
 db 0,0,0,9,9,9,9,9,9,9,9,9,9,9,0,0
 db 0,0,0,9,9,9,9,9,9,9,9,9,9,9,0,0
 db 0,0,0,10,10,10,11,11,11,1,1,11,0,0,0,0
 db 0,0,0,10,10,10,11,11,11,1,1,11,0,0,0,0
 db 0,0,0,10,10,10,11,11,11,11,11,11,0,0,0,0
 db 0,0,0,0,0,11,11,11,11,11,11,11,0,0,0,0
 db 0,0,0,0,12,13,13,12,12,12,13,13,0,0,0,0
 db 0,0,0,11,11,13,13,12,12,12,13,13,11,11,0,0
 db 0,0,0,11,11,13,13,12,12,12,13,13,11,11,0,0
 db 0,0,0,11,11,13,13,13,0,13,13,13,11,11,0,0
 db 0,0,0,0,0,13,13,13,0,13,1,1,1,1,1,0
 db 0,0,0,1,1,1,1,1,0,13,1,1,1,1,1,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
SpriteSmallJump:
 dw 16,16
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,9,9,9,9,9,9,9,9,0,0,0,0
 db 0,0,0,0,9,9,9,9,9,9,9,9,0,0,0,0
 db 0,0,0,9,9,9,9,9,9,9,9,9,9,9,0,0
 db 0,0,0,9,9,9,9,9,9,9,9,9,9,9,0,0
 db 0,0,0,10,10,10,11,11,11,1,1,11,0,0,0,0
 db 0,0,0,10,10,10,11,11,11,1,1,11,0,0,0,0
 db 0,0,0,10,10,10,11,11,11,11,11,11,0,0,0,0
 db 0,0,0,0,0,11,11,11,11,11,11,11,0,0,0,0
 db 0,0,0,0,12,13,13,12,12,12,13,13,0,0,0,0
 db 0,0,0,11,11,13,13,12,12,12,13,13,11,11,0,0
 db 0,0,0,11,11,13,13,12,12,12,13,13,11,11,0,0
 db 0,0,1,1,1,1,1,13,0,13,13,1,1,1,1,0
 db 0,0,1,1,1,1,1,13,0,13,13,1,1,1,1,0
 db 0,0,0,0,0,13,13,13,0,13,13,13,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
SpriteSuperStand:
 dw 16,32
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,9,9,9,9,9,9,9,9,0,0,0,0
 db 0,0,0,0,9,9,9,9,9,9,9,9,0,0,0,0
 db 0,0,0,9,9,9,9,9,9,9,9,9,9,9,0,0
 db 0,0,0,9,9,9,9,9,9,9,9,9,9,9,0,0
 db 0,0,0,10,10,10,11,11,11,1,1,11,0,0,0,0
 db 0,0,0,10,10,10,11,11,11,1,1,11,0,0,0,0
 db 0,0,0,10,10,10,11,11,11,11,11,11,0,0,0,0
 db 0,0,0,0,0,11,11,11,11,11,11,11,0,0,0,0
 db 0,0,0,0,12,13,13,12,12,12,13,13,0,0,0,0
 db 0,0,0,11,11,13,13,12,12,12,13,13,11,11,0,0
 db 0,0,0,11,11,13,13,12,12,12,13,13,11,11,0,0
 db 0,0,0,11,11,12,12,12,12,12,12,12,11,11,0,0
 db 0,0,0,11,11,12,12,12,12,12,12,12,11,11,0,0
 db 0,0,0,11,11,12,12,12,12,12,12,12,11,11,0,0
 db 0,0,0,11,11,12,12,12,12,12,12,12,11,11,0,0
 db 0,0,0,11,11,12,12,12,12,12,12,12,11,11,0,0
 db 0,0,0,11,11,12,12,12,12,12,12,12,11,11,0,0
 db 0,0,0,11,11,12,12,12,12,12,12,12,11,11,0,0
 db 0,0,0,11,11,12,12,12,12,12,12,12,11,11,0,0
 db 0,0,0,0,12,12,12,12,12,12,12,12,0,0,0,0
 db 0,0,0,0,12,12,12,12,12,12,12,12,0,0,0,0
 db 0,0,0,0,12,12,12,12,12,12,12,12,0,0,0,0
 db 0,0,0,0,12,12,12,12,12,12,12,12,0,0,0,0
 db 0,0,0,0,12,12,12,12,12,12,12,12,0,0,0,0
 db 0,0,0,0,12,12,12,12,12,12,12,12,0,0,0,0
 db 0,0,0,0,12,12,12,12,12,12,12,12,0,0,0,0
 db 0,0,0,0,0,13,13,13,0,13,13,13,0,0,0,0
 db 0,0,0,0,0,13,13,13,0,13,13,13,0,0,0,0
 db 0,0,0,0,1,1,1,1,0,1,1,1,1,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
SpriteSuperRun:
 dw 16,32
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,9,9,9,9,9,9,9,9,0,0,0,0
 db 0,0,0,0,9,9,9,9,9,9,9,9,0,0,0,0
 db 0,0,0,9,9,9,9,9,9,9,9,9,9,9,0,0
 db 0,0,0,9,9,9,9,9,9,9,9,9,9,9,0,0
 db 0,0,0,10,10,10,11,11,11,1,1,11,0,0,0,0
 db 0,0,0,10,10,10,11,11,11,1,1,11,0,0,0,0
 db 0,0,0,10,10,10,11,11,11,11,11,11,0,0,0,0
 db 0,0,0,0,0,11,11,11,11,11,11,11,0,0,0,0
 db 0,0,0,0,12,13,13,12,12,12,13,13,0,0,0,0
 db 0,0,0,11,11,13,13,12,12,12,13,13,11,11,0,0
 db 0,0,0,11,11,13,13,12,12,12,13,13,11,11,0,0
 db 0,0,0,11,11,12,12,12,12,12,12,12,11,11,0,0
 db 0,0,0,11,11,12,12,12,12,12,12,12,11,11,0,0
 db 0,0,0,11,11,12,12,12,12,12,12,12,11,11,0,0
 db 0,0,0,11,11,12,12,12,12,12,12,12,11,11,0,0
 db 0,0,0,11,11,12,12,12,12,12,12,12,11,11,0,0
 db 0,0,0,11,11,12,12,12,12,12,12,12,11,11,0,0
 db 0,0,0,11,11,12,12,12,12,12,12,12,11,11,0,0
 db 0,0,0,11,11,12,12,12,12,12,12,12,11,11,0,0
 db 0,0,0,0,12,12,12,12,12,12,12,12,0,0,0,0
 db 0,0,0,0,12,12,12,12,12,12,12,12,0,0,0,0
 db 0,0,0,0,12,12,12,12,12,12,12,12,0,0,0,0
 db 0,0,0,0,12,12,12,12,12,12,12,12,0,0,0,0
 db 0,0,0,0,12,12,12,12,12,12,12,12,0,0,0,0
 db 0,0,0,0,12,12,12,12,12,12,12,12,0,0,0,0
 db 0,0,0,0,12,12,12,12,12,12,12,12,0,0,0,0
 db 0,0,0,0,0,13,13,13,0,13,13,13,0,0,0,0
 db 0,0,0,0,0,13,13,13,0,13,1,1,1,1,1,0
 db 0,0,0,1,1,1,1,1,0,13,1,1,1,1,1,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
SpriteSuperJump:
 dw 16,32
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,9,9,9,9,9,9,9,9,0,0,0,0
 db 0,0,0,0,9,9,9,9,9,9,9,9,0,0,0,0
 db 0,0,0,9,9,9,9,9,9,9,9,9,9,9,0,0
 db 0,0,0,9,9,9,9,9,9,9,9,9,9,9,0,0
 db 0,0,0,10,10,10,11,11,11,1,1,11,0,0,0,0
 db 0,0,0,10,10,10,11,11,11,1,1,11,0,0,0,0
 db 0,0,0,10,10,10,11,11,11,11,11,11,0,0,0,0
 db 0,0,0,0,0,11,11,11,11,11,11,11,0,0,0,0
 db 0,0,0,0,12,13,13,12,12,12,13,13,0,0,0,0
 db 0,0,0,11,11,13,13,12,12,12,13,13,11,11,0,0
 db 0,0,0,11,11,13,13,12,12,12,13,13,11,11,0,0
 db 0,0,0,11,11,12,12,12,12,12,12,12,11,11,0,0
 db 0,0,0,11,11,12,12,12,12,12,12,12,11,11,0,0
 db 0,0,0,11,11,12,12,12,12,12,12,12,11,11,0,0
 db 0,0,0,11,11,12,12,12,12,12,12,12,11,11,0,0
 db 0,0,0,11,11,12,12,12,12,12,12,12,11,11,0,0
 db 0,0,0,11,11,12,12,12,12,12,12,12,11,11,0,0
 db 0,0,0,11,11,12,12,12,12,12,12,12,11,11,0,0
 db 0,0,0,11,11,12,12,12,12,12,12,12,11,11,0,0
 db 0,0,0,0,12,12,12,12,12,12,12,12,0,0,0,0
 db 0,0,0,0,12,12,12,12,12,12,12,12,0,0,0,0
 db 0,0,0,0,12,12,12,12,12,12,12,12,0,0,0,0
 db 0,0,0,0,12,12,12,12,12,12,12,12,0,0,0,0
 db 0,0,0,0,12,12,12,12,12,12,12,12,0,0,0,0
 db 0,0,0,0,12,12,12,12,12,12,12,12,0,0,0,0
 db 0,0,0,0,12,12,12,12,12,12,12,12,0,0,0,0
 db 0,0,1,1,1,1,1,13,0,13,13,1,1,1,1,0
 db 0,0,1,1,1,1,1,13,0,13,13,1,1,1,1,0
 db 0,0,0,0,0,13,13,13,0,13,13,13,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
SpriteGoomba:
 dw 16,16
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,10,10,10,10,10,10,10,10,0,0,0,0
 db 0,0,0,0,10,10,10,10,10,10,10,10,0,0,0,0
 db 0,0,0,0,10,10,10,10,10,10,10,10,0,0,0,0
 db 0,0,10,10,10,10,10,10,10,10,10,10,10,10,0,0
 db 0,0,10,10,15,15,10,10,10,10,15,15,10,10,0,0
 db 0,0,10,10,1,15,10,10,10,10,1,15,10,10,0,0
 db 0,0,10,10,1,15,10,10,10,10,1,15,10,10,0,0
 db 0,0,10,10,10,10,10,10,10,10,10,10,10,10,0,0
 db 0,0,10,10,10,10,10,10,10,10,10,10,10,10,0,0
 db 0,0,1,1,1,1,1,0,0,0,1,1,1,1,0,0
 db 0,0,1,1,1,1,1,0,0,0,1,1,1,1,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
SpriteFlat:
 dw 16,16
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,11,11,11,11,11,11,11,11,11,11,0,0,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,10,10,10,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,10,10,10,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
SpriteKoopa:
 dw 16,16
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,11,11,11,11,11,11,11,0,0,0,0,0
 db 0,0,0,0,11,11,11,11,1,1,11,0,0,0,0,0
 db 0,0,0,0,11,11,11,11,1,1,11,0,0,0,0,0
 db 0,0,0,0,11,11,11,11,11,11,11,0,0,0,0,0
 db 0,0,0,0,11,11,11,11,11,11,11,0,0,0,0,0
 db 0,0,0,6,6,6,6,6,6,6,6,6,6,0,0,0
 db 0,0,0,6,6,7,7,7,7,7,7,6,6,0,0,0
 db 0,0,0,6,6,7,7,7,7,7,7,6,6,0,0,0
 db 0,0,0,6,6,7,7,7,7,7,7,6,6,0,0,0
 db 0,0,0,6,6,7,7,7,7,7,7,6,6,0,0,0
 db 0,0,0,6,6,6,6,6,6,6,6,6,6,0,0,0
 db 0,0,0,11,11,11,11,0,0,11,11,11,11,0,0,0
 db 0,0,0,11,11,11,11,0,0,11,11,11,11,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
SpriteShell:
 dw 16,16
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,6,6,6,6,6,6,6,6,0,0,0,0
 db 0,0,0,0,6,6,6,6,6,6,6,6,0,0,0,0
 db 0,0,6,6,7,7,7,7,7,7,7,7,6,6,0,0
 db 0,0,6,6,7,7,7,7,7,7,7,7,6,6,0,0
 db 0,0,6,6,7,7,7,7,7,7,7,7,6,6,0,0
 db 0,0,6,6,7,7,7,7,7,7,7,7,6,6,0,0
 db 0,0,6,6,6,6,6,6,6,6,6,6,6,6,0,0
 db 0,0,8,8,8,8,8,8,8,8,8,8,8,8,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
SpriteMushroom:
 dw 16,16
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,9,9,9,9,9,9,0,0,0,0,0
 db 0,0,0,0,0,9,9,9,9,9,9,0,0,0,0,0
 db 0,0,9,8,8,8,9,9,9,9,9,9,9,9,0,0
 db 0,0,9,8,8,8,9,9,9,9,8,8,8,9,0,0
 db 0,0,9,8,8,8,9,9,9,9,8,8,8,9,0,0
 db 0,0,9,9,9,9,9,9,9,9,8,8,8,9,0,0
 db 0,0,9,9,9,9,9,9,9,9,9,9,9,9,0,0
 db 0,0,0,0,0,11,11,11,11,11,11,0,0,0,0,0
 db 0,0,0,0,0,11,1,11,11,1,11,0,0,0,0,0
 db 0,0,0,0,0,11,1,11,11,1,11,0,0,0,0,0
 db 0,0,0,0,0,11,11,11,11,11,11,0,0,0,0,0
 db 0,0,0,0,0,11,11,11,11,11,11,0,0,0,0,0
 db 0,0,0,0,0,11,11,11,11,11,11,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
SpriteCoin:
 dw 16,16
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,5,5,5,5,0,0,0,0,0,0
 db 0,0,0,0,5,5,5,5,5,5,5,5,0,0,0,0
 db 0,0,0,0,5,5,8,8,5,5,4,5,0,0,0,0
 db 0,0,0,0,5,5,8,8,5,5,4,5,0,0,0,0
 db 0,0,0,0,5,5,8,8,5,5,4,5,0,0,0,0
 db 0,0,0,0,5,5,8,8,5,5,4,5,0,0,0,0
 db 0,0,0,0,5,5,8,8,5,5,4,5,0,0,0,0
 db 0,0,0,0,5,5,8,8,5,5,4,5,0,0,0,0
 db 0,0,0,0,5,5,8,8,5,5,4,5,0,0,0,0
 db 0,0,0,0,5,5,8,8,5,5,4,5,0,0,0,0
 db 0,0,0,0,5,5,5,5,5,5,5,5,0,0,0,0
 db 0,0,0,0,0,0,5,5,5,5,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
TileGround:
 dw 16,16
 db 6,6,6,6,6,6,6,6,6,6,6,6,6,6,6,6
 db 6,6,6,6,6,6,6,6,6,6,6,6,6,6,6,6
 db 6,6,6,6,6,6,6,6,6,6,6,6,6,6,6,6
 db 10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10
 db 10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10
 db 10,10,10,10,10,10,10,10,10,10,10,10,10,11,11,10
 db 10,10,11,11,10,10,10,10,10,10,10,10,10,11,11,10
 db 10,10,11,11,10,10,10,10,10,10,10,10,10,10,10,10
 db 10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10
 db 10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10
 db 10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10
 db 10,10,10,10,10,10,10,10,10,11,11,10,10,10,10,10
 db 10,10,10,10,10,10,10,10,10,11,11,10,10,10,10,10
 db 10,10,10,10,11,11,10,10,10,10,10,10,10,10,10,10
 db 10,10,10,10,11,11,10,10,10,10,10,10,10,10,10,10
 db 10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10
TileBrick:
 dw 16,16
 db 11,11,11,11,11,11,11,11,11,11,11,11,11,11,11,11
 db 4,4,4,4,4,4,4,1,4,4,4,4,4,4,4,4
 db 4,4,4,4,4,4,4,1,4,4,4,4,4,4,4,4
 db 4,4,4,4,4,4,4,1,4,4,4,4,4,4,4,4
 db 4,4,4,4,4,4,4,1,4,4,4,4,4,4,4,4
 db 4,4,4,4,4,4,4,1,4,4,4,4,4,4,4,4
 db 4,4,4,4,4,4,4,1,4,4,4,4,4,4,4,4
 db 1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1
 db 4,4,4,1,4,4,4,4,4,4,4,4,1,4,4,4
 db 4,4,4,1,4,4,4,4,4,4,4,4,1,4,4,4
 db 4,4,4,1,4,4,4,4,4,4,4,4,1,4,4,4
 db 4,4,4,1,4,4,4,4,4,4,4,4,1,4,4,4
 db 4,4,4,1,4,4,4,4,4,4,4,4,1,4,4,4
 db 4,4,4,1,4,4,4,4,4,4,4,4,1,4,4,4
 db 4,4,4,1,4,4,4,4,4,4,4,4,1,4,4,4
 db 1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1
TileQuestionCoin:
 dw 16,16
 db 4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4
 db 4,5,5,5,5,5,5,5,5,5,5,5,5,5,5,4
 db 4,5,8,8,8,8,8,8,8,8,8,8,8,8,5,4
 db 4,5,5,5,5,5,5,5,5,5,5,5,5,5,5,4
 db 4,5,5,5,5,4,4,4,4,4,4,5,5,5,5,4
 db 4,5,5,5,5,5,5,5,5,4,4,5,5,5,5,4
 db 4,5,5,5,5,5,5,5,5,4,4,5,5,5,5,4
 db 4,5,5,5,5,5,5,4,4,4,4,5,5,5,5,4
 db 4,5,5,5,5,5,5,4,4,4,5,5,5,5,5,4
 db 4,5,5,5,5,5,5,4,4,5,5,5,5,5,5,4
 db 4,5,5,5,5,5,5,5,5,5,5,5,5,5,5,4
 db 4,5,5,5,5,5,5,5,5,5,5,5,5,5,5,4
 db 4,5,5,5,5,5,5,4,4,5,5,5,5,5,5,4
 db 4,5,5,5,5,5,5,5,5,5,5,5,5,5,5,4
 db 4,5,5,5,5,5,5,5,5,5,5,5,5,5,5,4
 db 4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4
TileQuestionMushroom:
 dw 16,16
 db 4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4
 db 4,5,5,5,5,5,5,5,5,5,5,5,5,5,5,4
 db 4,5,8,8,8,8,8,8,8,8,8,8,8,8,5,4
 db 4,5,5,5,5,5,5,5,5,5,5,5,5,5,5,4
 db 4,5,5,5,5,4,4,4,4,4,4,5,5,5,5,4
 db 4,5,5,5,5,5,5,5,5,4,4,5,5,5,5,4
 db 4,5,5,5,5,5,5,5,5,4,4,5,5,5,5,4
 db 4,5,5,5,5,5,5,4,4,4,4,5,5,5,5,4
 db 4,5,5,5,5,5,5,4,4,4,5,5,5,5,5,4
 db 4,5,5,5,5,5,5,4,4,5,5,5,5,5,5,4
 db 4,5,5,5,5,5,5,5,5,5,5,5,5,5,5,4
 db 4,5,5,5,5,5,5,5,5,5,5,5,5,5,5,4
 db 4,5,5,5,5,5,5,4,4,5,5,5,5,5,5,4
 db 4,5,5,5,5,5,5,5,5,5,5,5,5,5,5,4
 db 4,5,5,5,5,5,5,5,5,5,5,5,5,5,5,4
 db 4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4
TileEmpty:
 dw 16,16
 db 4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4
 db 4,10,10,10,10,10,10,10,10,10,10,10,10,10,10,4
 db 4,10,8,8,8,8,8,8,8,8,8,8,8,8,10,4
 db 4,10,10,10,10,10,10,10,10,10,10,10,10,10,10,4
 db 4,10,10,10,10,10,10,10,10,10,10,10,10,10,10,4
 db 4,10,10,10,10,10,10,10,10,10,10,10,10,10,10,4
 db 4,10,10,10,10,10,10,10,10,10,10,10,10,10,10,4
 db 4,10,10,10,10,10,10,10,10,10,10,10,10,10,10,4
 db 4,10,10,10,10,10,10,10,10,10,10,10,10,10,10,4
 db 4,10,10,10,10,10,10,10,10,10,10,10,10,10,10,4
 db 4,10,10,10,10,10,10,10,10,10,10,10,10,10,10,4
 db 4,10,10,10,10,10,10,10,10,10,10,10,10,10,10,4
 db 4,10,10,10,10,10,10,10,10,10,10,10,10,10,10,4
 db 4,10,10,10,10,10,10,10,10,10,10,10,10,10,10,4
 db 4,10,10,10,10,10,10,10,10,10,10,10,10,10,10,4
 db 4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4
TilePipeTL:
 dw 16,16
 db 7,7,7,7,7,7,7,7,7,7,7,7,7,7,7,7
 db 7,7,7,7,7,7,7,7,7,7,7,7,7,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,7,7,7,7,7,7,7,7,7,7,7,7,7,7
 db 7,7,7,7,7,7,7,7,7,7,7,7,7,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
TilePipeTR:
 dw 16,16
 db 7,7,7,7,7,7,7,7,7,7,7,7,7,7,7,7
 db 7,7,7,7,7,7,7,7,7,7,7,7,7,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,7,7,7,7,7,7,7,7,7,7,7,7,7,7
 db 7,7,7,7,7,7,7,7,7,7,7,7,7,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
TilePipeBL:
 dw 16,16
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
TilePipeBR:
 dw 16,16
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
 db 7,7,6,6,13,13,13,6,6,6,6,6,6,7,7,7
TileStair:
 dw 16,16
 db 11,11,11,11,11,11,11,11,11,11,11,11,11,11,11,11
 db 10,10,10,10,10,10,10,1,10,10,10,10,10,10,10,10
 db 10,10,10,10,10,10,10,1,10,10,10,10,10,10,10,10
 db 10,10,10,10,10,10,10,1,10,10,10,10,10,10,10,10
 db 10,10,10,10,10,10,10,1,10,10,10,10,10,10,10,10
 db 10,10,10,10,10,10,10,1,10,10,10,10,10,10,10,10
 db 10,10,10,10,10,10,10,1,10,10,10,10,10,10,10,10
 db 1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1
 db 10,10,10,1,10,10,10,10,10,10,10,10,1,10,10,10
 db 10,10,10,1,10,10,10,10,10,10,10,10,1,10,10,10
 db 10,10,10,1,10,10,10,10,10,10,10,10,1,10,10,10
 db 10,10,10,1,10,10,10,10,10,10,10,10,1,10,10,10
 db 10,10,10,1,10,10,10,10,10,10,10,10,1,10,10,10
 db 10,10,10,1,10,10,10,10,10,10,10,10,1,10,10,10
 db 10,10,10,1,10,10,10,10,10,10,10,10,1,10,10,10
 db 1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1
TilePole:
 dw 16,16
 db 0,0,0,0,0,0,0,8,8,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,8,8,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,8,8,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,8,8,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,8,8,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,8,8,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,8,8,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,8,8,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,8,8,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,8,8,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,8,8,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,8,8,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,8,8,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,8,8,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,8,8,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,8,8,0,0,0,0,0,0,0
TilePoleTop:
 dw 16,16
 db 0,0,0,0,0,0,0,8,8,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,8,8,0,0,0,0,0,0,0
 db 6,6,6,6,6,6,6,8,8,6,6,6,6,6,6,6
 db 6,6,6,6,6,6,6,8,8,6,6,6,6,6,6,6
 db 6,6,6,6,6,6,6,8,8,6,6,6,6,6,6,0
 db 6,6,6,6,6,6,6,8,8,6,6,6,6,6,0,0
 db 6,6,6,6,6,6,6,8,8,6,6,6,6,0,0,0
 db 6,6,6,6,6,6,6,8,8,6,6,6,0,0,0,0
 db 6,6,6,6,6,6,6,8,8,6,6,0,0,0,0,0
 db 6,6,6,6,6,6,6,8,8,6,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,8,8,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,8,8,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,8,8,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,8,8,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,8,8,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,8,8,0,0,0,0,0,0,0
SpriteCastle:
 dw 32,48
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,10,10,10,10,10,10,10,0,0,0,10,10,10,10,10,10,10,0,0,0,10,10,10,10,10,10,10,0,0,0,0
 db 0,10,10,10,10,10,10,10,0,0,0,10,10,10,10,10,10,10,0,0,0,10,10,10,10,10,10,10,0,0,0,0
 db 0,10,10,10,10,10,10,10,0,0,0,10,10,10,10,10,10,10,0,0,0,10,10,10,10,10,10,10,0,0,0,0
 db 0,10,10,10,10,10,10,10,0,0,0,10,10,10,10,10,10,10,0,0,0,10,10,10,10,10,10,10,0,0,0,0
 db 0,10,10,10,10,10,10,10,0,0,0,10,10,10,10,10,10,10,0,0,0,10,10,10,10,10,10,10,0,0,0,0
 db 0,10,10,10,10,10,10,10,0,0,0,10,10,10,10,10,10,10,0,0,0,10,10,10,10,10,10,10,0,0,0,0
 db 0,10,10,10,10,10,10,10,0,0,0,10,10,10,10,10,10,10,0,0,0,10,10,10,10,10,10,10,0,0,0,0
 db 0,10,10,10,10,10,10,10,0,0,0,10,10,10,10,10,10,10,0,0,0,10,10,10,10,10,10,10,0,0,0,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,0
 db 0,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,0
 db 0,10,10,10,10,10,1,1,1,1,10,10,10,10,10,10,10,10,10,10,10,10,10,1,1,1,1,10,10,10,10,0
 db 0,10,10,10,10,10,1,1,1,1,10,10,10,10,10,10,10,10,10,10,10,10,10,1,1,1,1,10,10,10,10,0
 db 0,10,10,10,10,10,1,1,1,1,10,10,10,10,10,10,10,10,10,10,10,10,10,1,1,1,1,10,10,10,10,0
 db 0,10,10,10,10,10,1,1,1,1,10,10,10,10,10,10,10,10,10,10,10,10,10,1,1,1,1,10,10,10,10,0
 db 0,10,10,10,10,10,1,1,1,1,10,10,10,10,10,10,10,10,10,10,10,10,10,1,1,1,1,10,10,10,10,0
 db 0,10,10,10,10,10,1,1,1,1,10,10,10,10,10,10,10,10,10,10,10,10,10,1,1,1,1,10,10,10,10,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,0
 db 0,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,1,1,1,1,1,1,1,1,1,10,10,10,10,10,10,10,10,10,10,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,1,1,1,1,1,1,1,1,1,10,10,10,10,10,10,10,10,10,10,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,1,1,1,1,1,1,1,1,1,10,10,10,10,10,10,10,10,10,10,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,1,1,1,1,1,1,1,1,1,10,10,10,10,10,10,10,10,10,10,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,1,1,1,1,1,1,1,1,1,10,10,10,10,10,10,10,10,10,10,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,1,1,1,1,1,1,1,1,1,10,10,10,10,10,10,10,10,10,10,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,1,1,1,1,1,1,1,1,1,10,10,10,10,10,10,10,10,10,10,0
 db 0,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,1,1,1,1,1,1,1,1,1,10,10,10,10,10,10,10,10,10,10,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,1,1,1,1,1,1,1,1,1,10,10,10,10,10,10,10,10,10,10,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,1,1,1,1,1,1,1,1,1,10,10,10,10,10,10,10,10,10,10,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,1,1,1,1,1,1,1,1,1,10,10,10,10,10,10,10,10,10,10,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,1,1,1,1,1,1,1,1,1,10,10,10,10,10,10,10,10,10,10,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,1,1,1,1,1,1,1,1,1,10,10,10,10,10,10,10,10,10,10,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,1,1,1,1,1,1,1,1,1,10,10,10,10,10,10,10,10,10,10,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,1,1,1,1,1,1,1,1,1,10,10,10,10,10,10,10,10,10,10,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,1,1,1,1,1,1,1,1,1,10,10,10,10,10,10,10,10,10,10,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,1,1,1,1,1,1,1,1,1,10,10,10,10,10,10,10,10,10,10,0
 db 0,10,10,10,10,10,10,10,10,10,10,10,1,1,1,1,1,1,1,1,1,10,10,10,10,10,10,10,10,10,10,0
SpriteHeart:
 dw 10,8
 db 0,0,0,0,0,0,0,0,0,0
 db 0,9,9,9,0,0,9,9,9,0
 db 9,9,9,9,9,9,9,9,9,9
 db 9,9,9,9,9,9,9,9,9,9
 db 0,9,9,9,9,9,9,9,9,0
 db 0,0,9,9,9,9,9,9,0,0
 db 0,0,0,9,9,9,9,0,0,0
 db 0,0,0,0,9,9,0,0,0,0
SpriteEmptyHeart:
 dw 10,8
 db 0,0,0,0,0,0,0,0,0,0
 db 0,14,14,14,0,0,14,14,14,0
 db 14,14,14,14,14,14,14,14,14,14
 db 14,14,1,1,1,1,1,1,14,14
 db 0,14,1,1,1,1,1,1,14,0
 db 0,0,14,14,14,14,14,14,0,0
 db 0,0,0,14,14,14,14,0,0,0
 db 0,0,0,0,14,14,0,0,0,0
Font:
 db 0,0,0,0,0
 db 0,0,0,0,0
 db 0,0,0,0,0
 db 0,0,0,0,0
 db 0,0,0,0,0
 db 0,0,0,0,0
 db 0,0,0,0,0
 db 0,0,0,0,0
 db 0,0,0,0,0
 db 0,0,0,0,0
 db 0,0,0,0,0
 db 0,2,7,2,0
 db 0,0,0,0,0
 db 0,0,7,0,0
 db 0,0,0,0,0
 db 0,0,0,0,0
 db 7,5,5,5,7
 db 2,6,2,2,7
 db 6,1,2,4,7
 db 6,1,2,1,6
 db 5,5,7,1,1
 db 7,4,6,1,6
 db 3,4,7,5,7
 db 7,1,2,2,2
 db 7,5,7,5,7
 db 7,5,7,1,6
 db 0,2,0,2,0
 db 0,0,0,0,0
 db 0,0,0,0,0
 db 0,0,0,0,0
 db 0,0,0,0,0
 db 6,1,2,0,2
 db 0,0,0,0,0
 db 2,5,7,5,5
 db 6,5,6,5,6
 db 3,4,4,4,3
 db 6,5,5,5,6
 db 7,4,6,4,7
 db 7,4,6,4,4
 db 3,4,5,5,3
 db 5,5,7,5,5
 db 7,2,2,2,7
 db 1,1,1,5,2
 db 5,5,6,5,5
 db 4,4,4,4,7
 db 5,7,7,5,5
 db 5,7,7,7,5
 db 2,5,5,5,2
 db 6,5,6,4,4
 db 2,5,5,7,3
 db 6,5,6,5,5
 db 3,4,2,1,6
 db 7,2,2,2,2
 db 5,5,5,5,7
 db 5,5,5,5,2
 db 5,5,7,7,5
 db 5,5,2,5,5
 db 5,5,2,2,2
 db 7,1,2,4,7
TilePointers: dw 0,TileGround,TileBrick,TileQuestionCoin,TileQuestionMushroom,TileEmpty,TilePipeTL,TilePipeTR,TilePipeBL,TilePipeBR,TileStair,SpriteCoin,TilePole
OriginalMap:
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,12,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,12,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,12,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,11,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,12,0,0,0,0,0,0
 db 0,0,0,4,0,3,0,2,2,2,0,0,0,0,0,0,0,0,11,11,11,0,0,3,2,2,2,0,0,0,0,0,0,0,0,11,11,11,0,4,0,3,0,0,0,0,0,0,0,10,0,0,0,12,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,6,7,0,0,0,0,0,0,0,0,0,0,0,0,11,0,0,0,0,10,10,0,0,0,12,0,0,0,0,0,0
 db 0,0,0,0,11,0,11,0,0,0,11,0,6,7,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,8,9,0,0,11,0,0,0,0,0,0,0,0,0,0,0,0,0,10,10,10,0,0,0,12,0,0,0,0,0,0
 db 0,0,0,0,0,0,0,0,0,0,0,0,8,9,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,8,9,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,10,10,10,10,0,0,0,10,0,0,0,0,0,0
 db 1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,0,0,0,1,1,1,1,1,1,1,1,1,1,1,1,1,1,0,0,0,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1
 db 1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,0,0,0,1,1,1,1,1,1,1,1,1,1,1,1,1,1,0,0,0,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1


Game: times GAME_BYTES db 0
OldKeyboard: dw 0,0
OldTimer: dw 0,0
Ticks: dw 0
Consumed: dw 0
Hooked: db 0
Prefix: db 0
SkipBytes: db 0
MemoryMessage: db 'Not enough DOS memory for the frame buffer.',13,10,'$'
align 2
StackBottom: times 4096 db 0
StackTop:
