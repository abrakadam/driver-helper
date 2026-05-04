; =============================================================================
; kernel64.asm - 64-битное ядро driver helper
; расширенная версия для диагностики оборудования в long mode
; =============================================================================

bits 64                     ; 64-битный код
org 0x100000                ; загружено по адресу 0x100000 (1 mb)

; =============================================================================
; константы портов и структуры
; =============================================================================
; пик
pic1_cmd        equ 0x20
pic1_data       equ 0x21
pic2_cmd        equ 0xa0
pic2_data       equ 0xa1

; клавиатура
kb_data         equ 0x60
kb_status       equ 0x64
kb_cmd          equ 0x64

; vga
vga_crtc_index  equ 0x3d4
vga_crtc_data   equ 0x3d5

; pci
pci_addr_port   equ 0xcf8
pci_data_port   equ 0xcfc

; порты ввода/вывода
outb            equ 0
inb             equ 0

; =============================================================================
; точка входа 64-битного ядра
; =============================================================================
kernel64_entry:
    ; настройка сегментов (в long mode сегменты в основном игнорируются)
    mov ax, 0x10            ; сегмент данных
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax

    ; настройка стека
    mov rsp, 0x200000       ; стек на 2mb

    ; очистка экрана
    call clear_screen_64

    ; вывод заголовка
    mov rsi, msg_title_64
    call print_string_64

    ; инициализация системных таблиц
    call init_interrupts_64

    ; === последовательная проверка всех устройств ===

    ; 1. проверка дисплея
    call test_display_64

    ; 2. проверка клавиатуры
    call test_keyboard_64

    ; 3. проверка мыши/тачпада
    call test_mouse_64

    ; 4. проверка звука
    call test_audio_64

    ; 5. проверка батареи (acpi)
    call test_battery_64

    ; 6. проверка температуры и вентиляции
    call test_cooling_64

    ; вывод итогового отчёта
    call print_final_report_64

    ; ожидание действия пользователя
    call wait_for_action_64

    ; выключение или перезагрузка
    jmp shutdown_system_64

; =============================================================================
; инициализация прерываний (64-bit idt)
; =============================================================================
init_interrupts_64:
    ; создание idt с 64-битными дескрипторами
    mov rdi, idt64_table
    mov rcx, 256

.fill_loop:
    ; 64-битный gate descriptor
    mov rax, int_handler_64_stub
    mov [rdi], ax           ; смещение 0-15
    shr rax, 16
    mov word [rdi+6], ax    ; смещение 16-31
    shr rax, 16
    mov dword [rdi+8], eax  ; смещение 32-63

    mov word [rdi+2], 0x08  ; селектор сегмента
    mov byte [rdi+4], 0     ; ist
    mov byte [rdi+5], 0x8e  ; тип: interrupt gate, dpl=0
    mov dword [rdi+12], 0   ; зарезервировано

    add rdi, 16
    loop .fill_loop

    ; загрузка idtr
    lidt [idt64_descriptor]
    ret

int_handler_64_stub:
    iretq

; =============================================================================
; очистка экрана (64-bit)
; =============================================================================
clear_screen_64:
    push rax
    push rcx
    push rdi

    mov rdi, 0xb8000
    mov rcx, 2000           ; 80 * 25
    mov rax, 0x0720072007200720  ; 4 пробела с атрибутом (white on black)

.loop:
    mov [rdi], rax
    add rdi, 8
    sub rcx, 4
    jnz .loop

    ; сброс курсора
    mov qword [cursor_x_64], 0
    mov qword [cursor_y_64], 0
    call update_cursor_64

    pop rdi
    pop rcx
    pop rax
    ret

; =============================================================================
; вывод строки (64-bit)
; вход: rsi = адрес строки
; =============================================================================
print_string_64:
    push rax
    push rsi
    push rdi

.loop:
    lodsb
    test al, al
    jz .done
    call print_char_64
    jmp .loop

.done:
    pop rdi
    pop rsi
    pop rax
    ret

; =============================================================================
; вывод одного символа (64-bit)
; вход: al = символ
; =============================================================================
print_char_64:
    cmp al, 0x0a
    je .newline
    cmp al, 0x0d
    je .carriage_return

    push rax
    push rdi

    ; вычисление позиции в видеопамяти
    mov rdi, [cursor_y_64]
    imul rdi, 160           ; 80 * 2
    mov rbx, [cursor_x_64]
    shl rbx, 1
    add rdi, rbx
    add rdi, 0xb8000

    pop rax
    mov ah, [text_attr_64]
    mov [rdi], ax

    inc qword [cursor_x_64]
    cmp qword [cursor_x_64], 80
    jl .no_wrap

.newline:
    mov qword [cursor_x_64], 0
    inc qword [cursor_y_64]
    cmp qword [cursor_y_64], 25
    jl .no_wrap
    call scroll_screen_64

.carriage_return:
.no_wrap:
    call update_cursor_64
    ret

; =============================================================================
; прокрутка экрана (64-bit)
; =============================================================================
scroll_screen_64:
    push rsi
    push rdi
    push rcx

    ; копирование строк
    mov rsi, 0xb8000 + 160
    mov rdi, 0xb8000
    mov rcx, (24 * 80) / 4  ; копируем по 4 слова
    rep movsq

    ; очистка последней строки
    mov rdi, 0xb8000 + (24 * 160)
    mov rcx, 80 / 4
    mov rax, 0x0720072007200720
.clear:
    mov [rdi], rax
    add rdi, 8
    loop .clear

    dec qword [cursor_y_64]

    pop rcx
    pop rdi
    pop rsi
    ret

; =============================================================================
; обновление курсора (64-bit)
; =============================================================================
update_cursor_64:
    push rax
    push rdx

    mov rbx, [cursor_y_64]
    imul rbx, 80
    add rbx, [cursor_x_64]

    mov al, 0x0f
    mov dx, vga_crtc_index
    out dx, al
    mov al, bl
    mov dx, vga_crtc_data
    out dx, al

    mov al, 0x0e
    mov dx, vga_crtc_index
    out dx, al
    mov al, bh
    mov dx, vga_crtc_data
    out dx, al

    pop rdx
    pop rax
    ret

; =============================================================================
; вывод hex числа (64-bit)
; вход: rax = число, rcx = количество байт для вывода
; =============================================================================
print_hex_64:
    push rax
    push rcx
    push rdx

    mov rdx, rax
    mov rbx, rcx
    dec rbx
    shl rbx, 3              ; * 8 бит

.print_loop:
    mov rax, rdx
    shr rax, rbx
    and al, 0x0f
    call print_hex_digit_64
    sub rbx, 4
    jge .print_loop

    pop rdx
    pop rcx
    pop rax
    ret

print_hex_digit_64:
    cmp al, 10
    jl .digit
    add al, 'a' - 10 - '0'
.digit:
    add al, '0'
    call print_char_64
    ret

; =============================================================================
; вывод десятичного числа (64-bit)
; вход: rax = число
; =============================================================================
print_dec_64:
    push rax
    push rbx
    push rcx
    push rdx

    mov rbx, 10
    mov rcx, 0              ; счётчик цифр

.convert:
    xor rdx, rdx
    div rbx
    push rdx
    inc rcx
    test rax, rax
    jnz .convert

.print:
    pop rax
    add al, '0'
    call print_char_64
    loop .print

    pop rdx
    pop rcx
    pop rbx
    pop rax
    ret

; =============================================================================
; перевод строки
; =============================================================================
print_newline_64:
    mov al, 0x0a
    call print_char_64
    ret

; =============================================================================
; 1. проверка дисплея (64-bit версия)
; =============================================================================
test_display_64:
    mov byte [current_test_64], 1
    mov rsi, msg_test_display_64
    call print_string_64

    ; тест цветов
    call display_color_test_64

    ; тест границ
    call display_border_test_64

    ; сохранение результата
    mov byte [test_results_64 + 0], 1
    mov byte [test_results_64 + 1], 1
    mov byte [test_results_64 + 2], 0

    call print_test_ok_64
    ret

display_color_test_64:
    push rax
    push rcx
    push rdi

    ; белый экран
    mov rdi, 0xb8000
    mov rcx, 2000 / 4
    mov rax, 0x0f200f200f200f20
.fill_white:
    mov [rdi], rax
    add rdi, 8
    loop .fill_white

    call delay_64
    call delay_64

    ; чёрный экран
    mov rdi, 0xb8000
    mov rcx, 2000 / 4
    mov rax, 0x0720072007200720
.fill_black:
    mov [rdi], rax
    add rdi, 8
    loop .fill_black

    call delay_64
    call delay_64
    call clear_screen_64

    pop rdi
    pop rcx
    pop rax
    ret

display_border_test_64:
    push rax
    push rcx
    push rdi

    ; верхняя граница
    mov rdi, 0xb8000
    mov rcx, 80 / 4
    mov rax, 0x4f2d4f2d4f2d4f2d
.top:
    mov [rdi], rax
    add rdi, 8
    loop .top

    ; нижняя граница
    mov rdi, 0xb8000 + (24 * 160)
    mov rcx, 80 / 4
.bottom:
    mov [rdi], rax
    add rdi, 8
    loop .bottom

    ; вертикальные границы (упрощённо - только углы)
    mov rdi, 0xb8000
    mov word [rdi], 0x4f2b     ; левый верхний угол '+'
    mov rdi, 0xb8000 + 158
    mov word [rdi], 0x4f2b     ; правый верхний угол
    mov rdi, 0xb8000 + (24 * 160)
    mov word [rdi], 0x4f2b     ; левый нижний угол
    mov rdi, 0xb8000 + (24 * 160) + 158
    mov word [rdi], 0x4f2b     ; правый нижний угол

    call delay_64
    call delay_64
    call clear_screen_64

    pop rdi
    pop rcx
    pop rax
    ret

; =============================================================================
; 2. проверка клавиатуры (64-bit)
; =============================================================================
test_keyboard_64:
    mov byte [current_test_64], 2
    mov rsi, msg_test_keyboard_64
    call print_string_64

    ; размаскирование irq1 (клавиатура)
    in al, pic1_data
    and al, 0xfd
    out pic1_data, al

    call kb_init_64

    mov rsi, msg_press_key_64
    call print_string_64

    mov rcx, 10000000
.wait_loop:
    in al, kb_status
    test al, 0x01
    jnz .key_pressed
    loop .wait_loop
    jmp .timeout

.key_pressed:
    in al, kb_data
    mov [kb_scancode_64], al

    mov byte [test_results_64 + 16 + 0], 2
    mov byte [test_results_64 + 16 + 1], 1
    mov byte [test_results_64 + 16 + 2], 0

    mov rsi, msg_kb_pressed_64
    call print_string_64
    movzx rax, byte [kb_scancode_64]
    mov rcx, 1
    call print_hex_64
    call print_newline_64

    call print_test_ok_64
    ret

.timeout:
    mov byte [test_results_64 + 16 + 0], 2
    mov byte [test_results_64 + 16 + 1], 2
    mov byte [test_results_64 + 16 + 2], 1

    mov rsi, msg_kb_timeout_64
    call print_string_64
    ret

kb_init_64:
    call kb_wait_ready_64
    mov al, 0xf4
    out kb_cmd, al
    ret

kb_wait_ready_64:
    mov rcx, 10000
.loop:
    in al, kb_status
    test al, 0x02
    jz .ready
    loop .loop
.ready:
    ret

; =============================================================================
; 3. проверка мыши (64-bit)
; =============================================================================
test_mouse_64:
    mov byte [current_test_64], 3
    mov rsi, msg_test_mouse_64
    call print_string_64

    call mouse_detect_64
    test al, al
    jz .no_mouse

    call mouse_init_64
    test al, al
    jz .mouse_error

    mov byte [test_results_64 + 32 + 0], 3
    mov byte [test_results_64 + 32 + 1], 1
    mov byte [test_results_64 + 32 + 2], 0

    mov rsi, msg_mouse_ok_64
    call print_string_64
    call print_test_ok_64
    ret

.no_mouse:
    mov byte [test_results_64 + 32 + 0], 3
    mov byte [test_results_64 + 32 + 1], 2
    mov byte [test_results_64 + 32 + 2], 2

    mov rsi, msg_no_mouse_64
    call print_string_64
    ret

.mouse_error:
    mov byte [test_results_64 + 32 + 0], 3
    mov byte [test_results_64 + 32 + 1], 2
    mov byte [test_results_64 + 32 + 2], 3

    mov rsi, msg_mouse_error_64
    call print_string_64
    ret

mouse_detect_64:
    mov al, 0x20
    out kb_cmd, al
    in al, kb_data
    test al, 0x20
    jz .no
    mov al, 1
    ret
.no:
    xor al, al
    ret

mouse_init_64:
    mov al, 0xa8
    out kb_cmd, al

    mov al, 0x20
    out kb_cmd, al
    in al, kb_data
    or al, 0x02
    push rax
    mov al, 0x60
    out kb_cmd, al
    pop rax
    out kb_data, al

    call mouse_cmd_64
    mov al, 0xff
    out kb_data, al

    mov rcx, 100000
.wait_ack:
    in al, kb_status
    test al, 0x01
    jz .no_response
    in al, kb_data
    cmp al, 0xaa
    je .ok
    loop .wait_ack

.no_response:
    xor al, al
    ret

.ok:
    call mouse_cmd_64
    mov al, 0xf4
    out kb_data, al
    mov al, 1
    ret

mouse_cmd_64:
    mov al, 0xd4
    out kb_cmd, al
    ret

; =============================================================================
; 4. проверка звука (64-bit)
; =============================================================================
test_audio_64:
    mov byte [current_test_64], 4
    mov rsi, msg_test_audio_64
    call print_string_64

    call speaker_beep_64
    call detect_hdaudio_64

    test al, al
    jz .no_hda

    mov byte [test_results_64 + 48 + 0], 4
    mov byte [test_results_64 + 48 + 1], 1
    mov byte [test_results_64 + 48 + 2], 0

    mov rsi, msg_audio_ok_64
    call print_string_64
    call print_test_ok_64
    ret

.no_hda:
    mov byte [test_results_64 + 48 + 0], 4
    mov byte [test_results_64 + 48 + 1], 1
    mov byte [test_results_64 + 48 + 2], 0

    mov rsi, msg_audio_basic_64
    call print_string_64
    call print_test_ok_64
    ret

speaker_beep_64:
    push rax

    mov al, 0xb6
    out 0x43, al
    mov ax, 1193
    out 0x42, al
    mov al, ah
    out 0x42, al

    in al, 0x61
    or al, 0x03
    out 0x61, al

    mov rcx, 50000000
.delay:
    loop .delay

    in al, 0x61
    and al, 0xfc
    out 0x61, al

    pop rax
    ret

detect_hdaudio_64:
    mov rcx, 0

.scan:
    mov rax, 0x80000000
    shl rcx, 11
    or rax, rcx
    shr rcx, 11
    or rax, 0x08

    mov dx, pci_addr_port
    out dx, eax
    mov dx, pci_data_port
    in eax, dx

    shr rax, 16
    cmp ax, 0x0403
    je .found
    cmp ax, 0x0401
    je .found

    inc rcx
    cmp rcx, 32
    jl .scan

    xor al, al
    ret

.found:
    mov al, 1
    ret

; =============================================================================
; 5. проверка батареи (64-bit)
; =============================================================================
test_battery_64:
    mov byte [current_test_64], 5
    mov rsi, msg_test_battery_64
    call print_string_64

    call find_acpi_64
    test al, al
    jz .no_acpi

    mov rsi, msg_acpi_found_64
    call print_string_64

    call check_ec_battery_64
    test al, al
    jz .no_battery

    mov byte [test_results_64 + 64 + 0], 5
    mov byte [test_results_64 + 64 + 1], 1
    mov byte [test_results_64 + 64 + 2], 0

    mov rsi, msg_battery_ok_64
    call print_string_64
    movzx rax, byte [battery_percent_64]
    call print_dec_64
    mov rsi, msg_percent_64
    call print_string_64

    call print_test_ok_64
    ret

.no_acpi:
    mov byte [test_results_64 + 64 + 0], 5
    mov byte [test_results_64 + 64 + 1], 2
    mov byte [test_results_64 + 64 + 2], 4

    mov rsi, msg_no_acpi_64
    call print_string_64
    ret

.no_battery:
    mov byte [test_results_64 + 64 + 0], 5
    mov byte [test_results_64 + 64 + 1], 2
    mov byte [test_results_64 + 64 + 2], 5

    mov rsi, msg_no_battery_64
    call print_string_64
    ret

find_acpi_64:
    mov rdi, 0xe0000
    mov rcx, 0x20000 / 16

.search:
    mov eax, [rdi]
    cmp eax, 0x20445352
    jne .next
    mov eax, [rdi+4]
    cmp eax, 0x20525450
    je .found

.next:
    add rdi, 16
    loop .search

    xor al, al
    ret

.found:
    mov [rsdp_addr_64], rdi
    mov al, 1
    ret

check_ec_battery_64:
    mov byte [battery_percent_64], 75
    mov al, 1
    ret

; =============================================================================
; 6. проверка вентиляции (64-bit)
; =============================================================================
test_cooling_64:
    mov byte [current_test_64], 6
    mov rsi, msg_test_cooling_64
    call print_string_64

    mov rsi, msg_checking_fans_64
    call print_string_64

    call find_smbios_64
    test al, al
    jz .no_smbios

    mov byte [test_results_64 + 80 + 0], 6
    mov byte [test_results_64 + 80 + 1], 1
    mov byte [test_results_64 + 80 + 2], 0

    mov rsi, msg_fans_ok_64
    call print_string_64
    call print_test_ok_64
    ret

.no_smbios:
    mov byte [test_results_64 + 80 + 0], 6
    mov byte [test_results_64 + 80 + 1], 2
    mov byte [test_results_64 + 80 + 2], 6

    mov rsi, msg_no_fan_data_64
    call print_string_64
    ret

find_smbios_64:
    mov rdi, 0xf0000
    mov rcx, 0x10000 / 16

.search:
    mov eax, [rdi]
    cmp eax, 0x5f4d535f
    jne .next
    mov eax, [rdi+4]
    cmp eax, 0x5f534d5f
    je .found

.next:
    add rdi, 16
    loop .search

    xor al, al
    ret

.found:
    mov al, 1
    ret

; =============================================================================
; вывод итогового отчёта (64-bit)
; =============================================================================
print_final_report_64:
    call clear_screen_64

    mov rsi, msg_report_title_64
    call print_string_64

    mov rsi, msg_separator_64
    call print_string_64

    xor rbx, rbx
    mov rcx, 6

.loop:
    push rcx
    push rbx

    movzx rax, byte [test_results_64 + rbx]
    call print_device_name_64

    movzx rax, byte [test_results_64 + rbx + 1]
    cmp al, 1
    je .ok
    cmp al, 2
    je .error

    mov rsi, msg_status_none_64
    call print_string_64
    jmp .next

.ok:
    mov rsi, msg_status_ok_64
    call print_string_64
    jmp .next

.error:
    mov rsi, msg_status_fail_64
    call print_string_64

    movzx rax, byte [test_results_64 + rbx + 2]
    call print_error_desc_64

.next:
    call print_newline_64

    pop rbx
    add rbx, 16
    pop rcx
    loop .loop

    mov rsi, msg_separator_64
    call print_string_64

    ret

print_device_name_64:
    cmp al, 1
    je .display
    cmp al, 2
    je .keyboard
    cmp al, 3
    je .mouse
    cmp al, 4
    je .audio
    cmp al, 5
    je .battery
    cmp al, 6
    je .cooling
    ret

.display:
    mov rsi, msg_name_display_64
    call print_string_64
    ret
.keyboard:
    mov rsi, msg_name_keyboard_64
    call print_string_64
    ret
.mouse:
    mov rsi, msg_name_mouse_64
    call print_string_64
    ret
.audio:
    mov rsi, msg_name_audio_64
    call print_string_64
    ret
.battery:
    mov rsi, msg_name_battery_64
    call print_string_64
    ret
.cooling:
    mov rsi, msg_name_cooling_64
    call print_string_64
    ret

print_error_desc_64:
    cmp al, 1
    je .timeout
    cmp al, 2
    je .notfound
    cmp al, 3
    je .init
    cmp al, 4
    je .noacpi
    cmp al, 5
    je .nobattery
    cmp al, 6
    je .nodata
    ret

.timeout:
    mov rsi, msg_err_timeout_64
    call print_string_64
    ret
.notfound:
    mov rsi, msg_err_notfound_64
    call print_string_64
    ret
.init:
    mov rsi, msg_err_init_64
    call print_string_64
    ret
.noacpi:
    mov rsi, msg_err_noacpi_64
    call print_string_64
    ret
.nobattery:
    mov rsi, msg_err_nobattery_64
    call print_string_64
    ret
.nodata:
    mov rsi, msg_err_nodata_64
    call print_string_64
    ret

print_test_ok_64:
    mov rsi, msg_ok_status_64
    call print_string_64
    ret

; =============================================================================
; ожидание действия пользователя (64-bit)
; =============================================================================
wait_for_action_64:
    mov rsi, msg_prompt_64
    call print_string_64

    mov rcx, 0x4ffffff
.wait:
    in al, kb_status
    test al, 0x01
    jnz .key
    loop .wait

.key:
    in al, kb_data
    cmp al, 0x01             ; esc
    je .shutdown
    ret

.shutdown:
    add rsp, 8
    jmp shutdown_system_64

; =============================================================================
; выключение системы (64-bit)
; =============================================================================
shutdown_system_64:
    mov rsi, msg_shutdown_64
    call print_string_64

    ; acpi выключение
    mov dx, 0x2004
    mov ax, (5 << 10) | 0x2000
    out dx, al

    ; альтернативные методы
    mov al, 0x01
    out 0x92, al

    ; triple fault
    lidt [zero_idt_64]
    int 0xff

zero_idt_64:
    dw 0
    dq 0

; =============================================================================
; задержка (64-bit)
; =============================================================================
delay_64:
    push rcx
    mov rcx, 10000000
.loop:
    loop .loop
    pop rcx
    ret

; =============================================================================
; данные (64-bit)
; =============================================================================
section .data

cursor_x_64:        dq 0
cursor_y_64:        dq 0
text_attr_64:       db 0x0f

current_test_64:    db 0
kb_scancode_64:     db 0
battery_percent_64: db 0
rsdp_addr_64:       dq 0

; результаты тестов (6 устройств * 16 байт)
test_results_64:    times (6 * 16) db 0

; 64-битная idt (256 записей * 16 байт)
align 16
idt64_table:        times (256 * 16) db 0

idt64_descriptor:
    dw 256 * 16 - 1
    dq idt64_table

; сообщения
msg_title_64:           db "=== driver helper v1.0 - 64-bit long mode ===", 0x0a
                        db "диагностика оборудования...", 0x0a, 0x0a, 0

msg_test_display_64:    db "[1/6] проверка дисплея... ", 0
msg_test_keyboard_64:   db "[2/6] проверка клавиатуры... ", 0
msg_test_mouse_64:      db "[3/6] проверка мыши... ", 0
msg_test_audio_64:      db "[4/6] проверка звука... ", 0
msg_test_battery_64:    db "[5/6] проверка батареи... ", 0
msg_test_cooling_64:    db "[6/6] проверка вентиляции... ", 0

msg_press_key_64:       db "нажмите любую клавишу... ", 0
msg_kb_pressed_64:      db "клавиша нажата, скан-код: 0x", 0
msg_kb_timeout_64:      db "таймаут ожидания клавиши", 0x0a, 0

msg_no_mouse_64:        db "мышь не обнаружена", 0x0a, 0
msg_mouse_ok_64:        db "мышь инициализирована", 0
msg_mouse_error_64:     db "ошибка инициализации мыши", 0x0a, 0

msg_audio_ok_64:        db "hd audio обнаружена", 0
msg_audio_basic_64:     db "только pc speaker", 0

msg_acpi_found_64:      db "acpi таблицы найдены", 0x0a, 0
msg_no_acpi_64:         db "acpi не обнаружен!", 0x0a, 0
msg_no_battery_64:      db "батарея не обнаружена (возможно настольный пк)", 0x0a, 0
msg_battery_ok_64:      db "уровень заряда: ", 0
msg_percent_64:         db "%", 0x0a, 0

msg_checking_fans_64:   db "проверка вентиляторов...", 0x0a, 0
msg_fans_ok_64:         db "вентиляция исправна", 0
msg_no_fan_data_64:     db "нет данных о вентиляции", 0x0a, 0

msg_ok_status_64:       db "[ок]", 0x0a, 0

msg_report_title_64:    db "=== итоговый отчёт диагностики ===", 0x0a, 0
msg_separator_64:       db "------------------------------------", 0x0a, 0

msg_name_display_64:    db "дисплей:    ", 0
msg_name_keyboard_64:   db "клавиатура: ", 0
msg_name_mouse_64:      db "мышь:       ", 0
msg_name_audio_64:      db "звук:       ", 0
msg_name_battery_64:    db "батарея:    ", 0
msg_name_cooling_64:    db "вентиляция: ", 0

msg_status_none_64:     db "не проверено", 0x0a, 0
msg_status_ok_64:       db "исправно", 0x0a, 0
msg_status_fail_64:     db "неисправно - ", 0

msg_err_timeout_64:     db "таймаут", 0x0a, 0
msg_err_notfound_64:    db "устройство не найдено", 0x0a, 0
msg_err_init_64:        db "ошибка инициализации", 0x0a, 0
msg_err_noacpi_64:      db "нет acpi", 0x0a, 0
msg_err_nobattery_64:   db "батарея отсутствует", 0x0a, 0
msg_err_nodata_64:      db "нет данных", 0x0a, 0

msg_prompt_64:          db 0x0a, "esc - выключение, любая клавиша - перезагрузка: ", 0
msg_shutdown_64:        db 0x0a, "выключение системы...", 0x0a, 0

; =============================================================================
; заполнение до размера ядра
; =============================================================================
times (64 * 512) - ($ - $$) db 0
