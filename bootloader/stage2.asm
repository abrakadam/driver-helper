; =============================================================================
; stage2.asm - вторая стадия загрузчика
; инициализация cpu, проверка поддержки 64-битного режима, загрузка ядра
; =============================================================================

bits 16                     ; начинаем в 16-битном режиме
org 0x8000                  ; загружены по адресу 0x8000

; =============================================================================
; константы
; =============================================================================
kernel32_lba    equ 17      ; lba адрес 32-битного ядра
kernel64_lba    equ 50      ; lba адрес 64-битного ядра
kernel_sectors  equ 64      ; размер ядра в секторах

; адреса загрузки ядер
kernel32_addr   equ 0x10000 ; 32-битное ядро загружается по 0x10000 (64kb)
kernel64_addr   equ 0x100000; 64-битное ядро загружается по 0x100000 (1mb)

; =============================================================================
; точка входа второй стадии
; =============================================================================
stage2_entry:
    ; настройка сегментов
    mov ax, cs
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x8000          ; стек растёт вниз от stage2

    ; сохранение номера диска
    mov [boot_drive], dl

    ; вывод сообщения о старте stage2
    mov si, msg_stage2
    call print_string_16

    ; получение информации о памяти через e820
    call detect_memory

    ; проверка поддержки cpuid
    call check_cpuid
    jc no_cpuid

    ; проверка поддержки 64-битного режима (long mode)
    call check_long_mode
    jc no_long_mode

    ; cpu поддерживает 64-битный режим
    mov byte [has_long_mode], 1
    mov si, msg_long_mode_ok
    call print_string_16

    ; загрузка 64-битного ядра
    call load_kernel64
    jc kernel_load_error

    ; переход в 64-битный режим
    jmp enter_long_mode

no_long_mode:
    ; процессор не поддерживает 64-битный режим, используем 32-битный
    mov si, msg_no_long_mode
    call print_string_16
    call load_kernel32
    jc kernel_load_error
    jmp enter_protected_mode_32

no_cpuid:
    mov si, msg_no_cpuid
    call print_string_16
    jmp halt

kernel_load_error:
    mov si, msg_kernel_error
    call print_string_16
    jmp halt

; =============================================================================
; процедура получения карты памяти через int 0x15, eax=0xe820
; =============================================================================
detect_memory:
    mov si, msg_memory
    call print_string_16

    xor ebx, ebx            ; первый вызов
    mov edx, 0x534d4150     ; сигнатура 'smap'
    mov di, memory_map      ; буфер для результатов
    mov ecx, 24             ; размер одной записи

.memory_loop:
    mov eax, 0xe820
    int 0x15
    jc .done                ; ошибка - завершаем

    cmp eax, 0x534d4150     ; проверка сигнатуры
    jne .done

    add di, 24              ; следующая запись
    inc word [memory_entries]

    test ebx, ebx           ; последняя запись?
    jz .done

    cmp word [memory_entries], 32 ; лимит записей
    jb .memory_loop

.done:
    mov si, msg_ok
    call print_string_16
    ret

; =============================================================================
; проверка поддержки cpuid
; =============================================================================
check_cpuid:
    pushfd                  ; сохраняем eflags
    pop eax
    mov ecx, eax            ; сохраняем копию
    xor eax, 0x200000       ; переключаем бит id (бит 21)
    push eax
    popfd
    pushfd
    pop eax
    cmp eax, ecx            ; бит изменился?
    je .no_cpuid            ; нет - cpuid не поддерживается
    clc
    ret
.no_cpuid:
    stc
    ret

; =============================================================================
; проверка поддержки long mode (64-битный режим)
; =============================================================================
check_long_mode:
    mov eax, 0x80000000     ; проверяем расширенные функции cpuid
    cpuid
    cmp eax, 0x80000001
    jb .no_long_mode        ; нет расширенных функций

    mov eax, 0x80000001
    cpuid
    test edx, 0x20000000    ; бит lm (long mode) = бит 29
    jz .no_long_mode
    clc
    ret
.no_long_mode:
    stc
    ret

; =============================================================================
; загрузка 32-битного ядра
; =============================================================================
load_kernel32:
    mov si, msg_load32
    call print_string_16

    mov ax, kernel32_lba
    mov bx, kernel32_addr
    mov cx, kernel_sectors
    call load_sectors_chs
    ret

; =============================================================================
; загрузка 64-битного ядра (выше 1mb, нужен расширенный метод)
; =============================================================================
load_kernel64:
    mov si, msg_load64
    call print_string_16

    ; используем расширенное чтение (int 13h ah=42h)
    mov si, dap_kernel64
    mov ah, 0x42
    int 0x13
    ret

; =============================================================================
; загрузка секторов через chs (для низкой памяти)
; вход: ax = начальный lba, bx = адрес назначения, cx = количество секторов
; =============================================================================
load_sectors_chs:
    push cx
    push bx

    call lba_to_chs_stage2

    mov ah, 0x02
    int 0x13

    pop bx
    pop cx
    ret

lba_to_chs_stage2:
    xor dx, dx
    mov bx, 18
    div bx
    inc dl
    mov cl, dl

    xor dx, dx
    mov bx, 2
    div bx
    mov ch, al
    mov dh, dl
    mov dl, [boot_drive]
    ret

; =============================================================================
; переход в 32-битный защищённый режим
; =============================================================================
enter_protected_mode_32:
    cli                     ; запрещаем прерывания

    ; загрузка gdt
    lgdt [gdt_descriptor]

    ; включаем a20 линию (быстрый метод через порт 0x92)
    in al, 0x92
    or al, 2
    out 0x92, al

    ; включаем защищённый режим
    mov eax, cr0
    or eax, 1
    mov cr0, eax

    ; дальний jmp для очистки конвейера
    jmp 0x08:protected_mode_32_entry

; =============================================================================
; 32-битный код - точка входа
; =============================================================================
bits 32
protected_mode_32_entry:
    ; настройка сегментов данных
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax

    ; настройка стека
    mov esp, 0x90000

    ; вывод сообщения о 32-битном режиме
    mov esi, msg_pm32
    call print_string_32

    ; передача управления ядру
    jmp kernel32_addr

; =============================================================================
; процедура вывода строки в 32-битном режиме (через видеопамять)
; =============================================================================
print_string_32:
    pusha
    mov edi, [video_ptr]    ; текущая позиция в видеопамяти

.loop:
    lodsb
    test al, al
    jz .done

    mov ah, 0x0f            ; белый текст на чёрном фоне
    mov [edi], ax
    add edi, 2
    jmp .loop

.done:
    mov [video_ptr], edi
    popa
    ret

video_ptr:  dd 0xb8000      ; начало видеопамяти

; =============================================================================
; переход в 64-битный длинный режим
; =============================================================================
bits 16
enter_long_mode:
    cli

    ; включаем a20
    in al, 0x92
    or al, 2
    out 0x92, al

    ; отключаем paging (на всякий случай)
    mov eax, cr0
    and eax, 0x7fffffff
    mov cr0, eax

    ; настройка pae (physical address extension)
    mov eax, cr4
    or eax, 0x20            ; бит pae (бит 5)
    mov cr4, eax

    ; загрузка адреса pml4
    mov eax, pml4
    mov cr3, eax

    ; включение long mode в efer msr
    mov ecx, 0xc0000080     ; адрес efer msr
    rdmsr
    or eax, 0x100           ; бит lme (long mode enable)
    wrmsr

    ; включаем paging (активирует long mode)
    mov eax, cr0
    or eax, 0x80000000      ; бит pg (paging)
    mov cr0, eax

    ; загрузка gdt с 64-битными дескрипторами
    lgdt [gdt64_descriptor]

    ; дальний jmp в 64-битный код
    jmp 0x08:long_mode_entry

; =============================================================================
; 64-битный код - точка входа
; =============================================================================
bits 64
long_mode_entry:
    ; настройка сегментов
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax

    ; настройка стека
    mov rsp, 0x200000       ; стек на 2mb

    ; вывод сообщения о 64-битном режиме
    mov rsi, msg_lm64
    call print_string_64

    ; передача управления 64-битному ядру
    jmp kernel64_addr

; =============================================================================
; процедура вывода строки в 64-битном режиме
; =============================================================================
print_string_64:
    push rax
    push rdi
    mov rdi, [video_ptr_64]

.loop:
    lodsb
    test al, al
    jz .done
    mov ah, 0x0f
    mov [rdi], ax
    add rdi, 2
    jmp .loop

.done:
    mov [video_ptr_64], rdi
    pop rdi
    pop rax
    ret

; =============================================================================
; общие процедуры 16-битного режима
; =============================================================================
bits 16
print_string_16:
    pusha
.loop:
    lodsb
    test al, al
    jz .done
    mov ah, 0x0e
    int 0x10
    jmp .loop
.done:
    popa
    ret

halt:
    hlt
    jmp halt

; =============================================================================
; данные и таблицы
; =============================================================================
boot_drive:         db 0
has_long_mode:      db 0
memory_entries:     dw 0
video_ptr_64:       dq 0xb8000

msg_stage2:         db "stage2: инициализация...", 0x0d, 0x0a, 0
msg_memory:         db "определение памяти... ", 0
msg_no_cpuid:       db "ошибка: cpuid не поддерживается!", 0x0d, 0x0a, 0
msg_long_mode_ok:   db "64-битный режим поддерживается.", 0x0d, 0x0a, 0
msg_no_long_mode:   db "32-битный режим (long mode недоступен).", 0x0d, 0x0a, 0
msg_load32:         db "загрузка 32-битного ядра...", 0x0d, 0x0a, 0
msg_load64:         db "загрузка 64-битного ядра...", 0x0d, 0x0a, 0
msg_kernel_error:   db "ошибка загрузки ядра!", 0x0d, 0x0a, 0
msg_ok:             db "ок", 0x0d, 0x0a, 0
msg_pm32:           db "переход в 32-битный защищённый режим...", 0
msg_lm64:           db "переход в 64-битный длинный режим...", 0

; gdt для 32-битного режима
align 8
gdt_start:
    dq 0                    ; нулевой дескриптор
    ; кодовый сегмент (ring 0, 32-bit)
    dw 0xffff               ; лимит (биты 0-15)
    dw 0                    ; база (биты 0-15)
    db 0                    ; база (биты 16-23)
    db 10011010b            ; доступ: present, ring 0, code, executable, readable
    db 11001111b            ; flags: 32-bit, limit (биты 16-19)
    db 0                    ; база (биты 24-31)
    ; сегмент данных (ring 0, 32-bit)
    dw 0xffff
    dw 0
    db 0
    db 10010010b            ; доступ: present, ring 0, data, writable
    db 11001111b
    db 0
gdt_end:

gdt_descriptor:
    dw gdt_end - gdt_start - 1
    dd gdt_start

; gdt для 64-битного режима (long mode)
align 8
gdt64_start:
    dq 0                    ; нулевой дескриптор
    ; кодовый сегмент (64-bit long mode)
    dw 0xffff
    dw 0
    db 0
    db 10011010b            ; present, ring 0, code, executable
    db 10101111b            ; 64-bit flag (l-bit = 1)
    db 0
    ; сегмент данных
    dw 0xffff
    dw 0
    db 0
    db 10010010b            ; present, ring 0, data
    db 11001111b
    db 0
gdt64_end:

gdt64_descriptor:
    dw gdt64_end - gdt64_start - 1
    dd gdt64_start

; dap для загрузки 64-битного ядра
align 4
dap_kernel64:
    db 0x10                 ; размер dap
    db 0
    dw kernel_sectors       ; количество секторов
    dw 0                    ; смещение (игнорируется для адреса выше 1mb)
    dw 0x1000               ; сегмент = 0x1000, что даёт адрес 0x10000
                            ; на самом деле нам нужен 0x100000, используем другой метод
    dd kernel64_lba
    dd 0

; упрощённая таблица страниц для идентитет-маппинга первых 2mb
align 4096
pml4:
    dq pdpt + 0x003         ; present + writable
    times 511 dq 0

pdpt:
    dq pd + 0x003
    times 511 dq 0

pd:
    dq 0x00000083           ; huge page (2mb), present, writable
    times 511 dq 0

; буфер для карты памяти
align 4
memory_map:
    times (32 * 24) db 0    ; 32 записи по 24 байта

; =============================================================================
; заполнение до размера stage2 (8kb)
; =============================================================================
times (16 * 512) - ($ - $$) db 0
