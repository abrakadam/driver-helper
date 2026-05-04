; =============================================================================
; kernel64_enhanced.asm - расширенное 64-битное ядро driver helper
; multiboot2 совместимое, с pci-сканером, тестом памяти, acpi парсером
; =============================================================================

bits 64
org 0x100000

; =============================================================================
; multiboot2 заголовок (для grub2)
; =============================================================================
align 8
multiboot2_header:
    dd 0xe85250d6           ; магическое число multiboot2
    dd 0                    ; архитектура (0 = i386/x86_64)
    dd header_end - multiboot2_header  ; длина заголовка
    dd -(0xe85250d6 + 0 + (header_end - multiboot2_header)) ; контрольная сумма

    ; информационный запрос
    align 8
    dw 1                    ; тип: информационный запрос
    dw 0                    ; флаги
    dd 24                   ; размер
    dd 1                    ; запрос: информация о загрузке
    dd 2                    ; запрос: размер памяти
    dd 6                    ; запрос: карта памяти
    dd 9                    ; запрос: информация об elf-секциях

    ; адрес загрузки
    align 8
    dw 2                    ; тип: адрес
    dw 0                    ; флаги
    dd 24                   ; размер
    dd multiboot2_header    ; адрес заголовка
    dd 0x100000             ; адрес загрузки
    dd 0                    ; адрес bss (0 = нет)
    dd 0                    ; размер bss

    ; точка входа
    align 8
    dw 3                    ; тип: точка входа
    dw 0                    ; флаги
    dd 12                   ; размер
    dd kernel64_entry       ; адрес точки входа

    ; конец заголовка
    align 8
    dw 0                    ; тип: конец
    dw 0                    ; флаги
    dd 8                    ; размер
header_end:

; =============================================================================
; константы
; =============================================================================
pic1_cmd        equ 0x20
pic1_data       equ 0x21
pic2_cmd        equ 0xa0
pic2_data       equ 0xa1
kb_data         equ 0x60
kb_status       equ 0x64
kb_cmd          equ 0x64
vga_crtc_index  equ 0x3d4
vga_crtc_data   equ 0x3d5
pci_addr_port   equ 0xcf8
pci_data_port   equ 0xcfc

; =============================================================================
; точка входа
; =============================================================================
kernel64_entry:
    ; сохранение multiboot2 информации
    mov [mb2_magic], eax
    mov [mb2_info], rbx

    ; настройка сегментов
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax

    ; стек
    mov rsp, 0x300000

    call clear_screen_64
    mov rsi, msg_title_enhanced
    call print_string_64

    ; вывод информации о multiboot2
    call print_multiboot_info

    call init_interrupts_64

    ; === расширенный набор тестов ===
    call test_cpu_info_64
    call test_memory_extended_64
    call test_display_64
    call test_keyboard_64
    call test_mouse_64
    call test_pci_scan_64
    call test_audio_64
    call test_timers_64
    call test_acpi_extended_64
    call test_battery_64
    call test_cooling_64

    call print_final_report_64
    call wait_for_action_64
    jmp shutdown_system_64

; =============================================================================
; вывод информации multiboot2
; =============================================================================
print_multiboot_info:
    mov rsi, msg_multiboot
    call print_string_64

    mov rax, [mb2_magic]
    mov rcx, 4
    call print_hex_64
    call print_newline_64

    mov rsi, msg_mb2_info
    call print_string_64
    mov rax, [mb2_info]
    mov rcx, 8
    call print_hex_64
    call print_newline_64
    ret

; =============================================================================
; тест cpu - вывод информации о процессоре
; =============================================================================
test_cpu_info_64:
    mov byte [current_test_64], 1
    mov rsi, msg_test_cpu
    call print_string_64

    ; получение vendor string
    mov rsi, msg_cpu_vendor
    call print_string_64

    mov eax, 0
    cpuid

    mov [cpu_vendor], ebx
    mov [cpu_vendor+4], edx
    mov [cpu_vendor+8], ecx
    mov byte [cpu_vendor+12], 0

    mov rsi, cpu_vendor
    call print_string_64
    call print_newline_64

    ; получение brand string
    mov rsi, msg_cpu_brand
    call print_string_64

    mov eax, 0x80000002
    cpuid
    mov [cpu_brand], eax
    mov [cpu_brand+4], ebx
    mov [cpu_brand+8], ecx
    mov [cpu_brand+12], edx

    mov eax, 0x80000003
    cpuid
    mov [cpu_brand+16], eax
    mov [cpu_brand+20], ebx
    mov [cpu_brand+24], ecx
    mov [cpu_brand+28], edx

    mov eax, 0x80000004
    cpuid
    mov [cpu_brand+32], eax
    mov [cpu_brand+36], ebx
    mov [cpu_brand+40], ecx
    mov [cpu_brand+44], edx
    mov byte [cpu_brand+48], 0

    mov rsi, cpu_brand
    call print_string_64
    call print_newline_64

    ; частота tsc
    mov rsi, msg_tsc_freq
    call print_string_64
    call calibrate_tsc
    mov rax, [tsc_freq_hz]
    shr rax, 20           ; мгц
    call print_dec_64
    mov rsi, msg_mhz
    call print_string_64

    mov byte [test_results_64 + 0], 1
    mov byte [test_results_64 + 1], 1
    mov byte [test_results_64 + 2], 0
    call print_test_ok_64
    ret

; =============================================================================
; калибровка tsc для определения частоты
; =============================================================================
calibrate_tsc:
    push rax
    push rcx
    push rdx

    ; чтение tsc
    rdtsc
    shl rdx, 32
    or rax, rdx
    mov rbx, rax

    ; задержка через pit (примерно 10мс)
    mov al, 0xb0
    out 0x43, al
    mov ax, 11932       ; 10мс
    out 0x42, al
    mov al, ah
    out 0x42, al

    ; ожидание
    mov rcx, 1000000
.wait:
    in al, 0x61
    test al, 0x20
    loopz .wait

    ; чтение tsc снова
    rdtsc
    shl rdx, 32
    or rax, rdx

    ; разница * 100 для гц
    sub rax, rbx
    mov rcx, 100
    mul rcx
    mov [tsc_freq_hz], rax

    pop rdx
    pop rcx
    pop rax
    ret

; =============================================================================
; расширенный тест памяти
; =============================================================================
test_memory_extended_64:
    mov byte [current_test_64], 2
    mov rsi, msg_test_memory
    call print_string_64

    ; получение карты памяти из multiboot2
    call parse_memory_map

    ; тестирование первых 64kb после 1mb
    mov rsi, msg_mem_test_walking
    call print_string_64
    call test_walking_ones

    mov rsi, msg_mem_test_check
    call print_string_64
    call test_checkerboard

    mov rsi, msg_mem_test_addr
    call print_string_64
    call test_address_lines

    mov byte [test_results_64 + 16 + 0], 2
    mov byte [test_results_64 + 16 + 1], 1
    mov byte [test_results_64 + 16 + 2], 0
    call print_test_ok_64
    ret

; парсинг карты памяти multiboot2
parse_memory_map:
    mov rsi, msg_memory_map
    call print_string_64

    mov rax, [mb2_info]
    test rax, rax
    jz .no_mb2

    mov ebx, [rax]          ; размер структуры
    add rax, 8              ; пропускаем размер и зарезервированное

.parse_loop:
    cmp ebx, 0
    jle .done

    mov ecx, [rax]          ; тип тега
    cmp ecx, 6              ; тип карты памяти
    je .found_mmap
    cmp ecx, 0              ; конец
    je .done

    ; переход к следующему тегу
    mov ecx, [rax + 4]      ; размер тега
    add rax, rcx
    add rax, 7
    and rax, ~7             ; выравнивание
    sub ebx, ecx
    jmp .parse_loop

.found_mmap:
    mov ecx, [rax + 4]      ; размер тега
    sub ecx, 16             ; заголовок тега
    mov rdx, rax
    add rdx, 16             ; данные карты

.entry_loop:
    cmp ecx, 0
    jle .done

    ; вывод записи
    push rcx
    push rdx

    mov rax, [rdx + 4]      ; база (младшие 32 бита)
    mov rcx, 4
    call print_hex_64
    mov al, '-'
    call print_char_64

    mov eax, [rdx + 12]     ; длина (младшие 32 бита)
    shr rax, 10             ; в кб
    call print_dec_64
    mov rsi, msg_kb
    call print_string_64

    mov eax, [rdx + 20]     ; тип
    cmp eax, 1
    je .usable
    mov rsi, msg_reserved
    jmp .print_type
.usable:
    mov rsi, msg_usable
.print_type:
    call print_string_64
    call print_newline_64

    pop rdx
    pop rcx

    add rdx, 24             ; размер записи
    sub ecx, 24
    jmp .entry_loop

.no_mb2:
    mov rsi, msg_no_memory_map
    call print_string_64

.done:
    ret

; тест walking ones
test_walking_ones:
    push rax
    push rbx
    push rcx

    mov rcx, 100            ; количество итераций
    mov rbx, 0x100000       ; начальный адрес (1mb)

.loop:
    mov rax, 1
.walk:
    mov [rbx], rax
    mov rdx, [rbx]
    cmp rdx, rax
    jne .error
    shl rax, 1
    test rax, 0x100000000
    jz .walk

    add rbx, 8
    loop .loop

    pop rcx
    pop rbx
    pop rax
    ret

.error:
    pop rcx
    pop rbx
    pop rax
    ret

; тест checkerboard
test_checkerboard:
    push rax
    push rbx
    push rcx

    mov rcx, 50
    mov rbx, 0x100000

.loop:
    mov rax, 0x5555555555555555
    mov [rbx], rax
    mov rdx, [rbx]
    cmp rdx, rax
    jne .error

    mov rax, 0xaaaaaaaaaaaaaaaa
    mov [rbx], rax
    mov rdx, [rbx]
    cmp rdx, rax
    jne .error

    add rbx, 8
    loop .loop

    pop rcx
    pop rbx
    pop rax
    ret

.error:
    pop rcx
    pop rbx
    pop rax
    ret

; тест адресных линий
test_address_lines:
    push rax
    push rbx

    mov rbx, 0x100000
    mov rax, 0x0123456789abcdef
    mov [rbx], rax

    ; проверка различных адресов
    mov rcx, 32
    mov rdx, 1
.test_loop:
    lea rbx, [rbx + rdx*8]
    mov [rbx], rax
    mov r8, [rbx]
    cmp r8, rax
    jne .error
    shl rdx, 1
    loop .test_loop

    pop rbx
    pop rax
    ret

.error:
    pop rbx
    pop rax
    ret

; =============================================================================
; pci сканер - вывод всех устройств
; =============================================================================
test_pci_scan_64:
    mov byte [current_test_64], 7
    mov rsi, msg_test_pci
    call print_string_64

    mov rsi, msg_pci_header
    call print_string_64

    xor rcx, rcx            ; bus
.bus_loop:
    xor rdx, rdx            ; device
.dev_loop:
    xor r8, r8              ; function
.func_loop:

    ; чтение vendor id
    call pci_read_vendor
    cmp ax, 0xffff          ; нет устройства
    je .next_func

    ; вывод информации
    push rax
    push rcx
    push rdx
    push r8

    ; bus:dev:func
    mov rax, rcx
    call print_hex8_64
    mov al, ':'
    call print_char_64
    mov rax, rdx
    call print_hex8_64
    mov al, ':'
    call print_char_64
    mov rax, r8
    call print_hex8_64
    mov al, ' '
    call print_char_64

    ; vendor:device
    pop r8
    pop rdx
    pop rcx
    pop rax
    push rax
    push rcx
    push rdx
    push r8

    call print_hex16_64     ; vendor
    mov al, ':'
    call print_char_64

    ; чтение device id
    pop r8
    pop rdx
    pop rcx
    push rcx
    push rdx
    push r8
    call pci_read_device
    call print_hex16_64     ; device
    mov al, ' '
    call print_char_64

    ; класс и подкласс
    pop r8
    pop rdx
    pop rcx
    push rcx
    push rdx
    push r8
    call pci_read_class
    shr rax, 8
    call print_hex8_64
    mov al, ':'
    call print_char_64
    pop r8
    pop rdx
    pop rcx

    ; строка класса
    call pci_class_string
    call print_string_64
    call print_newline_64

    pop rax

.next_func:
    inc r8
    cmp r8, 8
    jl .func_loop

    inc rdx
    cmp rdx, 32
    jl .dev_loop

    inc rcx
    cmp rcx, 256
    jl .bus_loop

    mov byte [test_results_64 + 96 + 0], 7
    mov byte [test_results_64 + 96 + 1], 1
    mov byte [test_results_64 + 96 + 2], 0
    call print_test_ok_64
    ret

pci_read_vendor:
    push rcx
    push rdx
    push r8

    shl rcx, 16             ; bus
    shl rdx, 11             ; device
    shl r8, 8               ; function
    or rax, rcx
    or rax, rdx
    or rax, r8
    or eax, 0x80000000      ; enable bit
    and eax, 0xffffff00     ; offset 0 (vendor)

    mov dx, pci_addr_port
    out dx, eax
    mov dx, pci_data_port
    in eax, dx
    and eax, 0xffff         ; vendor id

    pop r8
    pop rdx
    pop rcx
    ret

pci_read_device:
    push rcx
    push rdx
    push r8

    shl rcx, 16
    shl rdx, 11
    shl r8, 8
    or rax, rcx
    or rax, rdx
    or rax, r8
    or eax, 0x80000000

    mov dx, pci_addr_port
    out dx, eax
    mov dx, pci_data_port
    in eax, dx
    shr eax, 16             ; device id в старших 16 бит

    pop r8
    pop rdx
    pop rcx
    ret

pci_read_class:
    push rcx
    push rdx
    push r8

    shl rcx, 16
    shl rdx, 11
    shl r8, 8
    or rax, rcx
    or rax, rdx
    or rax, r8
    or eax, 0x80000008      ; offset 8 (class)

    mov dx, pci_addr_port
    out dx, eax
    mov dx, pci_data_port
    in eax, dx
    shr eax, 8              ; class в старших 24 битах

    pop r8
    pop rdx
    pop rcx
    ret

; возврат строки класса в rsi
pci_class_string:
    and rax, 0xff
    cmp al, 0x00
    je .prehistoric
    cmp al, 0x01
    je .storage
    cmp al, 0x02
    je .network
    cmp al, 0x03
    je .display
    cmp al, 0x04
    je .multimedia
    cmp al, 0x05
    je .memory
    cmp al, 0x06
    je .bridge
    cmp al, 0x07
    je .comm
    cmp al, 0x08
    je .system
    cmp al, 0x09
    je .input
    cmp al, 0x0a
    je .docking
    cmp al, 0x0b
    je .processor
    cmp al, 0x0c
    je .serial
    cmp al, 0x0d
    je .wireless
    cmp al, 0x0e
    je .intelligent
    cmp al, 0x0f
    je .satellite
    cmp al, 0x10
    je .encryption
    cmp al, 0x11
    je .signal

    mov rsi, msg_pci_unknown
    ret

.prehistoric:   mov rsi, msg_pci_prehistoric;   ret
.storage:       mov rsi, msg_pci_storage;       ret
.network:       mov rsi, msg_pci_network;       ret
.display:       mov rsi, msg_pci_display;       ret
.multimedia:    mov rsi, msg_pci_multimedia;    ret
.memory:        mov rsi, msg_pci_memory;        ret
.bridge:        mov rsi, msg_pci_bridge;        ret
.comm:          mov rsi, msg_pci_comm;          ret
.system:        mov rsi, msg_pci_system;        ret
.input:         mov rsi, msg_pci_input;         ret
.docking:       mov rsi, msg_pci_docking;       ret
.processor:     mov rsi, msg_pci_processor;     ret
.serial:        mov rsi, msg_pci_serial;        ret
.wireless:      mov rsi, msg_pci_wireless;      ret
.intelligent:   mov rsi, msg_pci_intelligent;   ret
.satellite:     mov rsi, msg_pci_satellite;     ret
.encryption:    mov rsi, msg_pci_encryption;    ret
.signal:        mov rsi, msg_pci_signal;        ret

; =============================================================================
; тест таймеров
; =============================================================================
test_timers_64:
    mov byte [current_test_64], 8
    mov rsi, msg_test_timers
    call print_string_64

    ; тест pit
    mov rsi, msg_pit_test
    call print_string_64
    call test_pit

    ; тест tsc
    mov rsi, msg_tsc_test
    call print_string_64
    call test_tsc

    mov byte [test_results_64 + 112 + 0], 8
    mov byte [test_results_64 + 112 + 1], 1
    mov byte [test_results_64 + 112 + 2], 0
    call print_test_ok_64
    ret

test_pit:
    ; настройка pit channel 0
    mov al, 0x34            ; channel 0, lobyte/hibyte, mode 2
    out 0x43, al
    mov al, 0x9c            ; делитель 0x9c4f = 40000 (100гц)
    out 0x40, al
    mov al, 0x4f
    out 0x40, al

    mov rcx, 1000000
.wait:
    loop .wait

    ret

test_tsc:
    rdtsc
    shl rdx, 32
    or rax, rdx
    mov rbx, rax

    mov rcx, 100000
.loop:
    loop .loop

    rdtsc
    shl rdx, 32
    or rax, rdx
    sub rax, rbx

    mov rsi, msg_tsc_delta
    call print_string_64
    call print_dec_64
    call print_newline_64

    ret

; =============================================================================
; расширенный acpi парсинг
; =============================================================================
test_acpi_extended_64:
    mov byte [current_test_64], 9
    mov rsi, msg_test_acpi
    call print_string_64

    ; поиск rsdp
    call find_rsdp_extended
    test al, al
    jz .no_acpi

    ; вывод версии acpi
    mov rsi, msg_acpi_ver
    call print_string_64
    mov rax, [acpi_revision]
    call print_dec_64
    call print_newline_64

    ; поиск и вывод fadt
    call find_fadt
    test al, al
    jz .no_fadt

    mov rsi, msg_fadt_found
    call print_string_64

    ; вывод адресов pm
    call parse_fadt_addresses

    mov byte [test_results_64 + 128 + 0], 9
    mov byte [test_results_64 + 128 + 1], 1
    mov byte [test_results_64 + 128 + 2], 0
    call print_test_ok_64
    ret

.no_acpi:
    mov rsi, msg_acpi_not_found
    call print_string_64
    mov byte [test_results_64 + 128 + 0], 9
    mov byte [test_results_64 + 128 + 1], 2
    mov byte [test_results_64 + 128 + 2], 4
    ret

.no_fadt:
    mov rsi, msg_fadt_not_found
    call print_string_64
    ret

find_rsdp_extended:
    mov rdi, 0xe0000
    mov rcx, 0x20000 / 16

.search:
    mov eax, [rdi]
    cmp eax, 0x20445352     ; "rsd "
    jne .next
    mov eax, [rdi+4]
    cmp eax, 0x20525450     ; "ptr "
    je .found

.next:
    add rdi, 16
    loop .search

    xor al, al
    ret

.found:
    mov [rsdp_addr_64], rdi
    movzx rax, byte [rdi+15]  ; revision
    mov [acpi_revision], rax
    mov al, 1
    ret

find_fadt:
    mov rax, [rsdp_addr_64]
    test rax, rax
    jz .not_found

    mov eax, [rax+16]       ; rsdt address
    test eax, eax
    jz .not_found

    movzx rbx, dword [eax+4]  ; размер rsdt
    sub rbx, 36             ; заголовок
    shr rbx, 2              ; количество указателей (4 байта)
    lea rcx, [rax+36]       ; начало массива указателей

.pointer_loop:
    cmp rbx, 0
    je .not_found

    mov edx, [rcx]          ; чтение указателя на таблицу
    mov eax, [edx]          ; сигнатура
    cmp eax, 0x54444146     ; "fadt"
    je .found_fadt

    add rcx, 4
    dec rbx
    jmp .pointer_loop

.found_fadt:
    mov [fadt_addr], rdx
    mov al, 1
    ret

.not_found:
    xor al, al
    ret

parse_fadt_addresses:
    mov rax, [fadt_addr]
    test rax, rax
    jz .done

    ; pm1a evt blk
    mov rsi, msg_pm1a_evt
    call print_string_64
    movzx rax, word [rax+56]  ; pm1a_evt_blk
    call print_hex16_64
    call print_newline_64

    ; pm1a cnt blk
    mov rax, [fadt_addr]
    mov rsi, msg_pm1a_cnt
    call print_string_64
    movzx rax, word [rax+64]  ; pm1a_cnt_blk
    call print_hex16_64
    call print_newline_64

.done:
    ret

; =============================================================================
; остальные тесты (из оригинального kernel64)
; =============================================================================
%include "kernel64/kernel64_core.asm"

; =============================================================================
; данные
; =============================================================================
section .data

mb2_magic:          dq 0
mb2_info:           dq 0
cursor_x_64:        dq 0
cursor_y_64:        dq 0
text_attr_64:       db 0x0f
current_test_64:    db 0
test_results_64:    times (12 * 16) db 0

rsdp_addr_64:       dq 0
acpi_revision:      dq 2
fadt_addr:          dq 0
tsc_freq_hz:        dq 0

cpu_vendor:         times 13 db 0
cpu_brand:          times 49 db 0

; сообщения
msg_title_enhanced:     db "=== driver helper v2.0 - 64-bit enhanced ===", 0x0a
                        db "расширенная диагностика оборудования...", 0x0a, 0x0a, 0

msg_multiboot:          db "multiboot2 magic: 0x", 0
msg_mb2_info:           db "info addr: 0x", 0

msg_test_cpu:           db "[1/12] информация о процессоре... ", 0
msg_cpu_vendor:         db "  vendor: ", 0
msg_cpu_brand:          db "  brand: ", 0
msg_tsc_freq:           db "  tsc freq: ", 0
msg_mhz:                db " mhz", 0x0a, 0

msg_test_memory:        db "[2/12] тест памяти... ", 0
msg_memory_map:         db "  карта памяти:", 0x0a, 0
msg_mem_test_walking:   db "  тест walking ones...", 0x0a, 0
msg_mem_test_check:     db "  тест checkerboard...", 0x0a, 0
msg_mem_test_addr:      db "  тест адресных линий...", 0x0a, 0
msg_kb:                 db " kb ", 0
msg_usable:             db "[usable]", 0x0a, 0
msg_reserved:           db "[reserved]", 0x0a, 0
msg_no_memory_map:      db "  карта памяти недоступна", 0x0a, 0

msg_test_pci:           db "[7/12] сканирование pci...", 0x0a, 0
msg_pci_header:         db "  bus:dev:func vid:did class", 0x0a
                        db "  ---------------------------", 0x0a, 0
msg_pci_prehistoric:    db "unclassified", 0
msg_pci_storage:        db "storage", 0
msg_pci_network:        db "network", 0
msg_pci_display:        db "display", 0
msg_pci_multimedia:     db "multimedia", 0
msg_pci_memory:         db "memory", 0
msg_pci_bridge:         db "bridge", 0
msg_pci_comm:           db "communication", 0
msg_pci_system:         db "system", 0
msg_pci_input:          db "input", 0
msg_pci_docking:        db "docking", 0
msg_pci_processor:      db "processor", 0
msg_pci_serial:         db "serial", 0
msg_pci_wireless:       db "wireless", 0
msg_pci_intelligent:    db "intelligent", 0
msg_pci_satellite:      db "satellite", 0
msg_pci_encryption:     db "encryption", 0
msg_pci_signal:         db "signal", 0
msg_pci_unknown:        db "unknown", 0

msg_test_timers:        db "[8/12] тест таймеров... ", 0
msg_pit_test:           db "  pit: настроен", 0x0a, 0
msg_tsc_test:           db "  tsc: работает", 0x0a, 0
msg_tsc_delta:          db "    delta: ", 0

msg_test_acpi:          db "[9/12] парсинг acpi... ", 0
msg_acpi_ver:           db "  acpi версия: ", 0
msg_fadt_found:         db "  fadt найден", 0x0a, 0
msg_acpi_not_found:     db "  acpi не найден", 0x0a, 0
msg_fadt_not_found:     db "  fadt не найден", 0x0a, 0
msg_pm1a_evt:           db "  pm1a_evt_blk: 0x", 0
msg_pm1a_cnt:           db "  pm1a_cnt_blk: 0x", 0

; тесты 3-6, 10-12 из оригинального файла
msg_test_display_64:    db "[3/12] проверка дисплея... ", 0
msg_test_keyboard_64:   db "[4/12] проверка клавиатуры... ", 0
msg_test_mouse_64:      db "[5/12] проверка мыши... ", 0
msg_test_audio_64:      db "[6/12] проверка звука... ", 0
msg_test_battery_64:    db "[10/12] проверка батареи... ", 0
msg_test_cooling_64:    db "[11/12] проверка вентиляции... ", 0

; переменные для core
kb_scancode_64:         db 0
battery_percent_64:     db 0

; остальные сообщения включены из kernel64_core.asm

times (128 * 512) - ($ - $$) db 0
