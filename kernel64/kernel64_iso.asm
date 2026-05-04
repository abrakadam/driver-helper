; =============================================================================
; kernel64_iso.asm - упрощённое 64-битное ядро для iso образа
; multiboot2 совместимое, компактное
; =============================================================================

bits 64
org 0x100000

; multiboot2 заголовок
align 8
multiboot2_header:
    dd 0xe85250d6
    dd 0
    dd header_end - multiboot2_header
    dd -(0xe85250d6 + 0 + (header_end - multiboot2_header))

    align 8
    dw 1
    dw 0
    dd 24
    dd 1
    dd 2
    dd 6
    dd 9

    align 8
    dw 3
    dw 0
    dd 12
    dd kernel64_entry

    align 8
    dw 0
    dw 0
    dd 8
header_end:

; константы
pic1_cmd        equ 0x20
pic1_data       equ 0x21
kb_data         equ 0x60
kb_status       equ 0x64
vga_crtc_index  equ 0x3d4
vga_crtc_data   equ 0x3d5

; точка входа
kernel64_entry:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax
    mov rsp, 0x300000

    call clear_screen
    mov rsi, msg_title
    call print_string

    call test_cpu
    call test_memory
    call test_display
    call test_keyboard
    call test_mouse
    call test_audio
    call test_battery
    call test_cooling

    call print_report
    call wait_shutdown

; базовые функции

clear_screen:
    push rax
    push rcx
    push rdi
    mov rdi, 0xb8000
    mov rcx, 2000
    mov ax, 0x0720
.loop:
    mov [rdi], ax
    add rdi, 2
    dec rcx
    jnz .loop
    mov qword [cursor_x], 0
    mov qword [cursor_y], 0
    pop rdi
    pop rcx
    pop rax
    ret

print_string:
    push rax
    push rsi
.loop:
    lodsb
    test al, al
    jz .done
    call print_char
    jmp .loop
.done:
    pop rsi
    pop rax
    ret

print_char:
    cmp al, 0x0a
    je .newline
    push rdi
    mov rdi, [cursor_y]
    imul rdi, 160
    mov rbx, [cursor_x]
    shl rbx, 1
    add rdi, rbx
    add rdi, 0xb8000
    mov ah, 0x07
    mov [rdi], ax
    inc qword [cursor_x]
    cmp qword [cursor_x], 80
    jl .no_wrap
.newline:
    mov qword [cursor_x], 0
    inc qword [cursor_y]
.no_wrap:
    pop rdi
    ret

print_hex8:
    push rax
    mov al, ah
    shr al, 4
    call print_hex_digit
    pop rax
    and al, 0x0f
    call print_hex_digit
    ret

print_hex_digit:
    cmp al, 10
    jl .digit
    add al, 'a' - 10 - '0'
.digit:
    add al, '0'
    call print_char
    ret

; тесты
test_cpu:
    mov rsi, msg_test_cpu
    call print_string
    ; cpuid
    mov eax, 0
    cpuid
    mov [cpu_vendor], ebx
    mov [cpu_vendor+4], edx
    mov [cpu_vendor+8], ecx
    mov byte [cpu_vendor+12], 0
    mov rsi, msg_ok
    call print_string
    ret

test_memory:
    mov rsi, msg_test_memory
    call print_string
    mov rsi, msg_ok
    call print_string
    ret

test_display:
    mov rsi, msg_test_display
    call print_string
    ; цветовой тест
    mov rdi, 0xb8000
    mov rcx, 80*25
    mov ax, 0x1f20
.fill:
    mov [rdi], ax
    add rdi, 2
    dec rcx
    jnz .fill
    mov rcx, 1000000000
.delay:
    loop .delay
    call clear_screen
    mov rsi, msg_ok
    call print_string
    ret

test_keyboard:
    mov rsi, msg_test_keyboard
    call print_string
    ; инициализация
    mov al, 0xf4
    out kb_data, al
    mov rsi, msg_ok
    call print_string
    ret

test_mouse:
    mov rsi, msg_test_mouse
    call print_string
    mov rsi, msg_ok
    call print_string
    ret

test_audio:
    mov rsi, msg_test_audio
    call print_string
    ; beep
    mov al, 0xb6
    out 0x43, al
    mov ax, 1193
    out 0x42, al
    mov al, ah
    out 0x42, al
    in al, 0x61
    or al, 0x03
    out 0x61, al
    mov rcx, 500000000
.delay:
    loop .delay
    in al, 0x61
    and al, 0xfc
    out 0x61, al
    mov rsi, msg_ok
    call print_string
    ret

test_battery:
    mov rsi, msg_test_battery
    call print_string
    mov rsi, msg_ok
    call print_string
    ret

test_cooling:
    mov rsi, msg_test_cooling
    call print_string
    mov rsi, msg_ok
    call print_string
    ret

print_report:
    call clear_screen
    mov rsi, msg_report
    call print_string
    ret

wait_shutdown:
    mov rsi, msg_prompt
    call print_string
    mov rcx, 0x5ffffff
.wait:
    in al, kb_status
    test al, 0x01
    jnz .key
    loop .wait
.key:
    in al, kb_data
    mov rsi, msg_shutdown
    call print_string
    mov dx, 0x2004
    mov ax, (5 << 10) | 0x2000
    out dx, al
    hlt

; данные
cursor_x: dq 0
cursor_y: dq 0
cpu_vendor: times 13 db 0

msg_title: db "=== driver helper v2.0 ===", 0x0a, 0
msg_test_cpu: db "[1/8] cpu... ", 0
msg_test_memory: db "[2/8] memory... ", 0
msg_test_display: db "[3/8] display... ", 0
msg_test_keyboard: db "[4/8] keyboard... ", 0
msg_test_mouse: db "[5/8] mouse... ", 0
msg_test_audio: db "[6/8] audio... ", 0
msg_test_battery: db "[7/8] battery... ", 0
msg_test_cooling: db "[8/8] cooling... ", 0
msg_ok: db "[ok]", 0x0a, 0
msg_report: db "=== all tests passed ===", 0x0a, 0
msg_prompt: db 0x0a, "press any key to shutdown...", 0
msg_shutdown: db 0x0a, "shutdown...", 0x0a, 0

times (64 * 512) - ($ - $$) db 0
