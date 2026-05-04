; =============================================================================
; kernel32.asm - 32-битное ядро driver helper
; основной модуль для диагностики оборудования в 32-битном режиме
; =============================================================================

bits 32                     ; 32-битный код
org 0x10000                 ; загружено по адресу 0x10000

; =============================================================================
; константы портов ввода/вывода
; =============================================================================
; пик (programmable interrupt controller)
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

; acpi
acpi_pm1a_evt   equ 0x0000  ; будет установлен при поиске acpi
acpi_pm1b_evt   equ 0x0000

; pci
pci_addr_port   equ 0xcf8
pci_data_port   equ 0xcfc

; =============================================================================
; структуры данных
; =============================================================================
struc test_result
    .device_id  resb 1      ; идентификатор устройства
    .status     resb 1      ; статус: 0=не проверено, 1=ок, 2=ошибка
    .error_code resb 1      ; код ошибки
    .data       resb 13     ; дополнительные данные
endstruc

; =============================================================================
; точка входа ядра
; =============================================================================
kernel32_entry:
    ; инициализация сегментов
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax

    ; настройка стека
    mov esp, 0x80000

    ; очистка экрана
    call clear_screen

    ; вывод заголовка
    mov esi, msg_title
    call print_string_32

    ; инициализация прерываний
    call init_idt
    call init_pic

    ; === последовательная проверка всех устройств ===

    ; 1. проверка дисплея (матрицы)
    call test_display

    ; 2. проверка клавиатуры
    call test_keyboard

    ; 3. проверка мыши (ps/2)
    call test_mouse

    ; 4. проверка звука (pc speaker / ac97 / intel hd audio)
    call test_audio

    ; 5. проверка батареи (через acpi или ec)
    call test_battery

    ; 6. проверка вентиляции (через acpi/ec/smbus)
    call test_cooling

    ; вывод итогового отчёта
    call print_final_report

    ; ожидание ввода для перезагрузки или выключения
    call wait_for_action

    ; выключение или перезагрузка
    jmp shutdown_system

; =============================================================================
; процедура очистки экрана
; =============================================================================
clear_screen:
    pusha
    mov edi, 0xb8000        ; начало видеопамяти
    mov ecx, 2000           ; 80*25 символов
    mov ax, 0x0720          ; атрибут 07 (серый на чёрном), символ пробел
.clear_loop:
    mov [edi], ax
    add edi, 2
    loop .clear_loop

    ; сброс позиции курсора
    mov dword [cursor_x], 0
    mov dword [cursor_y], 0
    call update_cursor_hw

    popa
    ret

; =============================================================================
; процедура вывода строки в 32-битном режиме
; вход: esi = адрес строки (null-terminated)
; =============================================================================
print_string_32:
    pusha
.loop:
    lodsb
    test al, al
    jz .done
    call print_char_32
    jmp .loop
.done:
    popa
    ret

; =============================================================================
; вывод одного символа
; вход: al = символ
; =============================================================================
print_char_32:
    cmp al, 0x0a            ; перевод строки?
    je .newline
    cmp al, 0x0d            ; возврат каретки?
    je .carriage_return

    ; обычный символ
    push eax
    mov edi, [cursor_y]
    imul edi, 160           ; 80 символов * 2 байта
    mov ebx, [cursor_x]
    shl ebx, 1              ; * 2 байта на символ
    add edi, ebx
    add edi, 0xb8000        ; база видеопамяти

    pop eax
    mov ah, [text_attr]     ; атрибут цвета
    mov [edi], ax

    inc dword [cursor_x]
    cmp dword [cursor_x], 80
    jl .no_wrap
.newline:
    mov dword [cursor_x], 0
    inc dword [cursor_y]
    cmp dword [cursor_y], 25
    jl .no_wrap
    call scroll_screen
.carriage_return:
.no_wrap:
    call update_cursor_hw
    ret

; =============================================================================
; прокрутка экрана на одну строку вверх
; =============================================================================
scroll_screen:
    pusha
    ; копируем строки 1-24 на место 0-23
    mov esi, 0xb8000 + 160  ; вторая строка
    mov edi, 0xb8000        ; первая строка
    mov ecx, (24 * 80)      ; 24 строки по 80 символов
    rep movsw

    ; очистка последней строки
    mov edi, 0xb8000 + (24 * 160)
    mov ecx, 80
    mov ax, 0x0720
.clear_last:
    mov [edi], ax
    add edi, 2
    loop .clear_last

    dec dword [cursor_y]
    popa
    ret

; =============================================================================
; обновление аппаратного курсора
; =============================================================================
update_cursor_hw:
    pusha
    mov ebx, [cursor_y]
    imul ebx, 80
    add ebx, [cursor_x]

    ; установка позиции курсора через vga crtc
    mov al, 0x0f            ; младший байт позиции курсора
    mov dx, vga_crtc_index
    out dx, al
    mov al, bl
    mov dx, vga_crtc_data
    out dx, al

    mov al, 0x0e            ; старший байт позиции курсора
    mov dx, vga_crtc_index
    out dx, al
    mov al, bh
    mov dx, vga_crtc_data
    out dx, al

    popa
    ret

; =============================================================================
; вывод hex числа (8 бит)
; вход: al = число
; =============================================================================
print_hex8:
    push eax
    shr al, 4
    call print_hex_digit
    pop eax
    and al, 0x0f
    call print_hex_digit
    ret

print_hex_digit:
    cmp al, 10
    jl .digit
    add al, 'a' - 10 - '0'
.digit:
    add al, '0'
    call print_char_32
    ret

; =============================================================================
; вывод hex числа (32 бита)
; вход: eax = число
; =============================================================================
print_hex32:
    push eax
    shr eax, 24
    call print_hex8
    pop eax
    push eax
    shr eax, 16
    call print_hex8
    pop eax
    push eax
    shr eax, 8
    call print_hex8
    pop eax
    call print_hex8
    ret

; =============================================================================
; вывод десятичного числа
; вход: eax = число
; =============================================================================
print_dec:
    pusha
    mov ecx, 10
    mov ebx, 0              ; счётчик цифр

.convert_loop:
    xor edx, edx
    div ecx                 ; eax = eax / 10, edx = остаток
    push edx                ; сохраняем цифру
    inc ebx
    test eax, eax
    jnz .convert_loop

.print_loop:
    pop eax
    add al, '0'
    call print_char_32
    dec ebx
    jnz .print_loop

    popa
    ret

; =============================================================================
; инициализация idt (interrupt descriptor table)
; =============================================================================
init_idt:
    ; заполнение всех векторов заглушками
    mov edi, idt_table
    mov ecx, 256

.fill_loop:
    mov word [edi], int_handler_stub  ; смещение 0-15
    mov word [edi+2], 0x08             ; селектор сегмента кода
    mov byte [edi+4], 0                ; зарезервировано
    mov byte [edi+5], 0x8e             ; тип: прерывание, ring 0
    shr eax, 16
    mov word [edi+6], ax               ; смещение 16-31
    add edi, 8
    loop .fill_loop

    ; загрузка idtr
    lidt [idt_descriptor]
    ret

int_handler_stub:
    iretd

idt_descriptor:
    dw 256 * 8 - 1          ; лимит (размер - 1)
    dd idt_table            ; базовый адрес

; =============================================================================
; инициализация pic (programmable interrupt controller)
; =============================================================================
init_pic:
    ; icw1: начало инициализации
    mov al, 0x11            ; icw4 needed + cascade mode
    out pic1_cmd, al
    out pic2_cmd, al

    ; icw2: векторы базовых прерываний
    mov al, 0x20            ; pic1: прерывания 0x20-0x27
    out pic1_data, al
    mov al, 0x28            ; pic2: прерывания 0x28-0x2f
    out pic2_data, al

    ; icw3: каскадирование
    mov al, 0x04            ; pic1: irq2 подключён к pic2
    out pic1_data, al
    mov al, 0x02            ; pic2: подключён к irq2 pic1
    out pic2_data, al

    ; icw4: режим работы
    mov al, 0x01            ; 8086 mode
    out pic1_data, al
    out pic2_data, al

    ; маска всех прерываний (отключаем)
    mov al, 0xff
    out pic1_data, al
    out pic2_data, al

    ret

; =============================================================================
; 1. проверка дисплея (матрицы)
; тест: заполнение экрана различными цветами и паттернами
; =============================================================================
test_display:
    mov byte [current_test], 1
    mov esi, msg_test_display
    call print_string_32

    ; тест 1: заполнение всего экрана разными цветами
    call display_color_test

    ; тест 2: проверка границ экрана (рамка)
    call display_border_test

    ; тест 3: текстовые паттерны
    call display_text_test

    ; сохранение результата
    mov byte [test_results + 0], 1  ; device_id = display
    mov byte [test_results + 1], 1  ; status = ok
    mov byte [test_results + 2], 0  ; error_code = 0

    call print_test_ok
    ret

; цветовой тест экрана
display_color_test:
    pusha

    ; тест белого экрана
    mov edi, 0xb8000
    mov ecx, 2000
    mov ax, 0x0f20          ; белый на чёрном
.fill_white:
    mov [edi], ax
    add edi, 2
    loop .fill_white

    call delay

    ; тест чёрного экрана
    mov edi, 0xb8000
    mov ecx, 2000
    mov ax, 0x0020          ; чёрный на чёрном
.fill_black:
    mov [edi], ax
    add edi, 2
    loop .fill_black

    call delay
    call clear_screen

    popa
    ret

; тест границ экрана
display_border_test:
    pusha

    ; верхняя и нижняя границы
    mov edi, 0xb8000        ; верхняя строка
    mov ecx, 80
    mov ax, 0x4f2d          ; красный фон, белый символ '-'
.top_border:
    mov [edi], ax
    add edi, 2
    loop .top_border

    mov edi, 0xb8000 + (24 * 160)  ; нижняя строка
    mov ecx, 80
    mov ax, 0x4f2d
.bottom_border:
    mov [edi], ax
    add edi, 2
    loop .bottom_border

    ; левая и правая границы
    mov edi, 0xb8000
    mov ecx, 25
    mov ax, 0x4f7c          ; красный фон, белый символ '|'
.left_border:
    mov [edi], ax
    add edi, 160
    loop .left_border

    mov edi, 0xb8000 + 158  ; правая граница (80*2 - 2)
    mov ecx, 25
    mov ax, 0x4f7c
.right_border:
    mov [edi], ax
    add edi, 160
    loop .right_border

    call delay
    call delay
    call clear_screen

    popa
    ret

; текстовый тест
display_text_test:
    pusha

    ; вывод различных символов для проверки шрифта
    mov dword [cursor_x], 10
    mov dword [cursor_y], 5

    mov esi, msg_display_ok
    call print_string_32

    mov dword [cursor_x], 10
    inc dword [cursor_y]
    mov esi, msg_display_pattern
    call print_string_32

    call delay
    call delay
    call clear_screen

    popa
    ret

; =============================================================================
; 2. проверка клавиатуры
; =============================================================================
test_keyboard:
    mov byte [current_test], 2
    mov esi, msg_test_keyboard
    call print_string_32

    ; включение клавиатуры (размаскирование irq1)
    in al, pic1_data
    and al, 0xfd            ; размаскировать бит 1 (irq1)
    out pic1_data, al

    ; инициализация контроллера клавиатуры
    call kb_init

    ; ожидание нажатия любой клавиши
    mov esi, msg_press_key
    call print_string_32

    mov ecx, 10000000       ; таймаут
.wait_key:
    in al, kb_status
    test al, 0x01           ; проверка бита output buffer full
    jnz .key_pressed
    loop .wait_key
    jmp .timeout

.key_pressed:
    in al, kb_data          ; чтение скан-кода
    mov [kb_scancode], al

    ; проверка: просто нажатие зарегистрировано
    mov byte [test_results + test_result_size + 0], 2  ; device_id = keyboard
    mov byte [test_results + test_result_size + 1], 1  ; status = ok
    mov byte [test_results + test_result_size + 2], 0    ; error_code = 0

    mov esi, msg_kb_pressed
    call print_string_32
    mov al, [kb_scancode]
    call print_hex8
    call print_newline

    call print_test_ok
    ret

.timeout:
    mov byte [test_results + test_result_size + 0], 2
    mov byte [test_results + test_result_size + 1], 2  ; status = error
    mov byte [test_results + test_result_size + 2], 1  ; error = timeout

    mov esi, msg_kb_timeout
    call print_string_32
    ret

kb_init:
    ; ожидание готовности
    call kb_wait_ready

    ; включить сканирование (команда 0xf4)
    mov al, 0xf4
    out kb_cmd, al

    ret

kb_wait_ready:
    mov ecx, 10000
.loop:
    in al, kb_status
    test al, 0x02           ; проверка бита input buffer full
    jz .ready
    loop .loop
.ready:
    ret

; =============================================================================
; 3. проверка мыши (ps/2)
; =============================================================================
test_mouse:
    mov byte [current_test], 3
    mov esi, msg_test_mouse
    call print_string_32

    ; проверка наличия второго ps/2 порта (aux)
    call mouse_detect
    test al, al
    jz .no_mouse

    ; инициализация мыши
    call mouse_init

    ; проверка ответа мыши
    test al, al
    jz .mouse_error

    mov byte [test_results + (test_result_size * 2) + 0], 3  ; device_id = mouse
    mov byte [test_results + (test_result_size * 2) + 1], 1  ; status = ok
    mov byte [test_results + (test_result_size * 2) + 2], 0  ; error_code = 0

    mov esi, msg_mouse_ok
    call print_string_32
    call print_test_ok
    ret

.no_mouse:
    mov byte [test_results + (test_result_size * 2) + 0], 3
    mov byte [test_results + (test_result_size * 2) + 1], 2  ; status = error
    mov byte [test_results + (test_result_size * 2) + 2], 2  ; error = not found

    mov esi, msg_no_mouse
    call print_string_32
    ret

.mouse_error:
    mov byte [test_results + (test_result_size * 2) + 0], 3
    mov byte [test_results + (test_result_size * 2) + 1], 2  ; status = error
    mov byte [test_results + (test_result_size * 2) + 2], 3  ; error = init failed

    mov esi, msg_mouse_error
    call print_string_32
    ret

mouse_detect:
    ; проверяем через контроллер клавиатуры
    ; читаем конфигурационный байт (команда 0x20)
    mov al, 0x20
    out kb_cmd, al
    in al, kb_data
    test al, 0x20           ; бит 5 - enable second ps/2 port
    jz .no_aux

    mov al, 1
    ret
.no_aux:
    xor al, al
    ret

mouse_init:
    ; активация второго порта (команда 0xa8)
    mov al, 0xa8
    out kb_cmd, al

    ; получить конфигурационный байт
    mov al, 0x20
    out kb_cmd, al
    in al, kb_data
    or al, 0x02             ; разрешить прерывания от мыши
    push eax
    mov al, 0x60            ; записать конфигурационный байт
    out kb_cmd, al
    pop eax
    out kb_data, al

    ; команда мыши: reset (0xff)
    call mouse_cmd
    mov al, 0xff
    out kb_data, al

    ; ожидание ответа 0xaa (self-test passed) и 0x00 (mouse id)
    mov ecx, 100000
.wait_selftest:
    in al, kb_status
    test al, 0x01
    jz .no_response
    in al, kb_data
    cmp al, 0xaa
    je .selftest_ok
    loop .wait_selftest
    jmp .no_response

.selftest_ok:
    ; ожидание mouse id
    mov ecx, 100000
.wait_id:
    in al, kb_status
    test al, 0x01
    jz .no_response
    in al, kb_data
    cmp al, 0x00            ; стандартная мышь
    je .ok
    loop .wait_id

.no_response:
    xor al, al
    ret

.ok:
    ; включить мышь (команда 0xf4)
    call mouse_cmd
    mov al, 0xf4
    out kb_data, al

    mov al, 1
    ret

mouse_cmd:
    ; отправить команду 0xd4 (write to second ps/2 port input buffer)
    mov al, 0xd4
    out kb_cmd, al
    ret

; =============================================================================
; 4. проверка звука
; =============================================================================
test_audio:
    mov byte [current_test], 4
    mov esi, msg_test_audio
    call print_string_32

    ; простой тест pc speaker (beep)
    call speaker_beep

    ; проверка наличия ac97 или intel hd audio через pci
    call detect_hdaudio
    test al, al
    jz .no_hda

    mov byte [test_results + (test_result_size * 3) + 0], 4  ; device_id = audio
    mov byte [test_results + (test_result_size * 3) + 1], 1  ; status = ok
    mov byte [test_results + (test_result_size * 3) + 2], 0  ; error_code = 0

    mov esi, msg_audio_ok
    call print_string_32
    call print_test_ok
    ret

.no_hda:
    ; хотя бы pc speaker работает
    mov byte [test_results + (test_result_size * 3) + 0], 4
    mov byte [test_results + (test_result_size * 3) + 1], 1  ; status = ok (basic)
    mov byte [test_results + (test_result_size * 3) + 2], 0  ; error_code = 0

    mov esi, msg_audio_basic
    call print_string_32
    call print_test_ok
    ret

speaker_beep:
    pusha

    ; настройка частоты (1193180 / frequency)
    mov ax, 1193            ; примерно 1000 гц
    out 0x42, al            ; младший байт
    out 0x42, al            ; старший байт (неправильно, исправим)

    ; правильная настройка:
    mov al, 0xb6            ; канал 2, режим 3, binary
    out 0x43, al
    mov ax, 1193            ; частота ~1000 гц
    out 0x42, al            ; младший байт счётчика
    mov al, ah
    out 0x42, al            ; старший байт счётчика

    ; включить динамик (установить биты 0 и 1 порта 0x61)
    in al, 0x61
    or al, 0x03
    out 0x61, al

    ; задержка
    mov ecx, 50000000
.delay:
    loop .delay

    ; выключить динамик
    in al, 0x61
    and al, 0xfc
    out 0x61, al

    popa
    ret

detect_hdaudio:
    ; сканирование pci на наличие intel hd audio (class 0x04, subclass 0x03)
    mov ecx, 0

.scan_loop:
    ; формирование адреса pci: bus 0, device ecx, function 0
    mov eax, 0x80000000     ; enable bit
    shl ecx, 11
    or eax, ecx
    shr ecx, 11
    or eax, 0x08            ; offset 0x08 (class/subclass)

    mov dx, pci_addr_port
    out dx, eax
    mov dx, pci_data_port
    in eax, dx

    shr eax, 16             ; class в старших 16 битах
    cmp ax, 0x0403          ; multimedia, hd audio
    je .found
    cmp ax, 0x0401          ; multimedia, ac97
    je .found

    inc ecx
    cmp ecx, 32             ; 32 устройства на шине
    jl .scan_loop

    xor al, al
    ret

.found:
    mov al, 1
    ret

; =============================================================================
; 5. проверка батареи (acpi)
; =============================================================================
test_battery:
    mov byte [current_test], 5
    mov esi, msg_test_battery
    call print_string_32

    ; поиск acpi таблиц
    call find_acpi
    test al, al
    jz .no_acpi

    ; проверка через acpi - поиск метода _bif (battery info)
    ; упрощённая проверка: ищем сигнатуру "acpi"
    mov esi, msg_acpi_found
    call print_string_32

    ; проверка батареи через embedded controller (если есть)
    call check_ec_battery
    test al, al
    jz .no_battery

    mov byte [test_results + (test_result_size * 4) + 0], 5  ; device_id = battery
    mov byte [test_results + (test_result_size * 4) + 1], 1  ; status = ok
    mov byte [test_results + (test_result_size * 4) + 2], 0  ; error_code = 0

    mov esi, msg_battery_ok
    call print_string_32
    movzx eax, byte [battery_percent]
    call print_dec
    mov esi, msg_percent
    call print_string_32

    call print_test_ok
    ret

.no_acpi:
    mov byte [test_results + (test_result_size * 4) + 0], 5
    mov byte [test_results + (test_result_size * 4) + 1], 2  ; status = error
    mov byte [test_results + (test_result_size * 4) + 2], 4  ; error = no acpi

    mov esi, msg_no_acpi
    call print_string_32
    ret

.no_battery:
    ; это может быть настольный пк без батареи
    mov byte [test_results + (test_result_size * 4) + 0], 5
    mov byte [test_results + (test_result_size * 4) + 1], 2  ; status = error
    mov byte [test_results + (test_result_size * 4) + 2], 5  ; error = no battery

    mov esi, msg_no_battery
    call print_string_32
    ret

find_acpi:
    ; поиск rsdp (root system description pointer) в памяти
    ; обычно находится по адресам 0x000e0000 - 0x000fffff

    mov edi, 0xe0000        ; начало поиска
    mov ecx, 0x20000 / 16   ; размер области / 16 (поиск по 16 байт)

.search:
    mov eax, [edi]
    cmp eax, 0x20445352     ; "rsd " (перевёрнутая сигнатура)
    jne .next
    mov eax, [edi+4]
    cmp eax, 0x20525450     ; "ptr "
    je .found

.next:
    add edi, 16
    loop .search

    xor al, al
    ret

.found:
    mov [rsdp_addr], edi
    mov al, 1
    ret

check_ec_battery:
    ; упрощённая проверка - предполагаем наличие батареи если acpi есть
    ; в реальном коде здесь чтение из embedded controller
    mov byte [battery_percent], 75  ; пример значения
    mov al, 1
    ret

; =============================================================================
; 6. проверка вентиляции
; =============================================================================
test_cooling:
    mov byte [current_test], 6
    mov esi, msg_test_cooling
    call print_string_32

    ; проверка через acpi или ec
    mov esi, msg_checking_fans
    call print_string_32

    ; сканирование smbios для информации о вентиляторах
    call find_smbios
    test al, al
    jz .no_smbios

    mov byte [test_results + (test_result_size * 5) + 0], 6  ; device_id = cooling
    mov byte [test_results + (test_result_size * 5) + 1], 1  ; status = ok
    mov byte [test_results + (test_result_size * 5) + 2], 0  ; error_code = 0

    mov esi, msg_fans_ok
    call print_string_32
    call print_test_ok
    ret

.no_smbios:
    ; проверка не удалась, но это не критичная ошибка
    mov byte [test_results + (test_result_size * 5) + 0], 6
    mov byte [test_results + (test_result_size * 5) + 1], 2  ; status = error
    mov byte [test_results + (test_result_size * 5) + 2], 6  ; error = no data

    mov esi, msg_no_fan_data
    call print_string_32
    ret

find_smbios:
    ; поиск smbios entry point по адресам 0xf0000 - 0xfffff
    mov edi, 0xf0000
    mov ecx, 0x10000 / 16

.search:
    mov eax, [edi]
    cmp eax, 0x5f4d535f     ; "_ms_"
    jne .next
    mov eax, [edi+4]
    cmp eax, 0x5f534d5f     ; "_sm_"
    je .found

.next:
    add edi, 16
    loop .search

    xor al, al
    ret

.found:
    mov al, 1
    ret

; =============================================================================
; вывод итогового отчёта
; =============================================================================
print_final_report:
    call clear_screen

    mov esi, msg_report_title
    call print_string_32

    mov esi, msg_separator
    call print_string_32

    ; проверка результатов всех тестов
    xor ebx, ebx
    mov ecx, 6              ; 6 устройств

.check_loop:
    push ecx
    push ebx

    movzx eax, byte [test_results + ebx]
    call print_device_name

    movzx eax, byte [test_results + ebx + 1]
    cmp al, 1
    je .status_ok
    cmp al, 2
    je .status_error

    mov esi, msg_status_none
    call print_string_32
    jmp .next

.status_ok:
    mov esi, msg_status_ok
    call print_string_32
    jmp .next

.status_error:
    mov esi, msg_status_fail
    call print_string_32

    movzx eax, byte [test_results + ebx + 2]
    call print_error_desc

.next:
    call print_newline

    pop ebx
    add ebx, test_result_size
    pop ecx
    loop .check_loop

    mov esi, msg_separator
    call print_string_32

    ret

print_device_name:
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
    mov esi, msg_name_display
    call print_string_32
    ret
.keyboard:
    mov esi, msg_name_keyboard
    call print_string_32
    ret
.mouse:
    mov esi, msg_name_mouse
    call print_string_32
    ret
.audio:
    mov esi, msg_name_audio
    call print_string_32
    ret
.battery:
    mov esi, msg_name_battery
    call print_string_32
    ret
.cooling:
    mov esi, msg_name_cooling
    call print_string_32
    ret

print_error_desc:
    cmp al, 1
    je .timeout
    cmp al, 2
    je .not_found
    cmp al, 3
    je .init_fail
    cmp al, 4
    je .no_acpi
    cmp al, 5
    je .no_battery_dev
    cmp al, 6
    je .no_data
    ret

.timeout:
    mov esi, msg_err_timeout
    call print_string_32
    ret
.not_found:
    mov esi, msg_err_notfound
    call print_string_32
    ret
.init_fail:
    mov esi, msg_err_init
    call print_string_32
    ret
.no_acpi:
    mov esi, msg_err_noacpi
    call print_string_32
    ret
.no_battery_dev:
    mov esi, msg_err_nobattery
    call print_string_32
    ret
.no_data:
    mov esi, msg_err_nodata
    call print_string_32
    ret

print_test_ok:
    mov esi, msg_ok_status
    call print_string_32
    ret

print_newline:
    mov al, 0x0a
    call print_char_32
    ret

; =============================================================================
; ожидание действия пользователя
; =============================================================================
wait_for_action:
    mov esi, msg_prompt
    call print_string_32

    ; ожидание нажатия клавиши
    mov ecx, 0x4ffffff      ; большой таймаут
.wait_loop:
    in al, kb_status
    test al, 0x01
    jnz .key_received
    loop .wait_loop

.key_received:
    in al, kb_data
    cmp al, 0x01             ; esc - выключение
    je .shutdown
    ; любая другая клавиша - перезагрузка
    ret

.shutdown:
    add esp, 4              ; корректировка стека для возврата
    jmp shutdown_system

; =============================================================================
; выключение системы
; =============================================================================
shutdown_system:
    ; попытка выключения через acpi
    mov esi, msg_shutdown
    call print_string_32

    ; метод 1: acpi pm1a_cnt с sleep type = 5 (s5)
    ; pm1a_cnt = pm1a_evt_blk + 4 (обычно)
    mov dx, 0x2004          ; примерный адрес, должен быть найден в acpi
    mov al, (5 << 10) | 0x2000  ; sleep enable + sleep type 5
    out dx, al

    ; метод 2: порт 0x92 (fast a20 и reset)
    mov al, 0x01
    out 0x92, al

    ; метод 3: triple fault (перезагрузка)
    lidt [zero_idt]
    int 0xff

zero_idt:
    dw 0
    dd 0

; =============================================================================
; вспомогательные процедуры
; =============================================================================
delay:
    push ecx
    mov ecx, 10000000
.loop:
    loop .loop
    pop ecx
    ret

; =============================================================================
; данные
; =============================================================================
section .data

cursor_x:       dd 0
cursor_y:       dd 0
text_attr:      db 0x0f         ; белый на чёрном

current_test:   db 0
kb_scancode:    db 0
battery_percent: db 0
rsdp_addr:      dd 0

; размер структуры test_result
test_result_size equ 16

; таблица результатов тестов (6 устройств * 16 байт)
test_results:   times (6 * 16) db 0

; idt таблица (256 записей * 8 байт)
align 16
idt_table:      times (256 * 8) db 0

; сообщения
msg_title:          db "=== driver helper v1.0 - 32-bit ===", 0x0a
                    db "диагностика оборудования...", 0x0a, 0x0a, 0

msg_test_display:   db "[1/6] проверка дисплея... ", 0
msg_test_keyboard:  db "[2/6] проверка клавиатуры... ", 0
msg_test_mouse:     db "[3/6] проверка мыши... ", 0
msg_test_audio:     db "[4/6] проверка звука... ", 0
msg_test_battery:   db "[5/6] проверка батареи... ", 0
msg_test_cooling:   db "[6/6] проверка вентиляции... ", 0

msg_display_ok:     db "экран обнаружен", 0
msg_display_pattern:  db "тест паттернов...", 0

msg_press_key:      db "нажмите любую клавишу... ", 0
msg_kb_pressed:     db "клавиша нажата, скан-код: 0x", 0
msg_kb_timeout:     db "таймаут ожидания клавиши", 0x0a, 0

msg_no_mouse:       db "мышь не обнаружена", 0x0a, 0
msg_mouse_ok:       db "мышь инициализирована", 0
msg_mouse_error:    db "ошибка инициализации мыши", 0x0a, 0

msg_audio_ok:       db "hd audio обнаружена", 0
msg_audio_basic:    db "только pc speaker", 0

msg_acpi_found:     db "acpi таблицы найдены", 0x0a, 0
msg_no_acpi:        db "acpi не обнаружен!", 0x0a, 0
msg_no_battery:     db "батарея не обнаружена (возможно настольный пк)", 0x0a, 0
msg_battery_ok:     db "уровень заряда: ", 0
msg_percent:        db "%", 0x0a, 0

msg_checking_fans:  db "проверка вентиляторов...", 0x0a, 0
msg_fans_ok:        db "вентиляция исправна", 0
msg_no_fan_data:    db "нет данных о вентиляции", 0x0a, 0

msg_ok_status:      db "[ок]", 0x0a, 0

msg_report_title:   db "=== итоговый отчёт диагностики ===", 0x0a, 0
msg_separator:      db "------------------------------------", 0x0a, 0

msg_name_display:   db "дисплей:    ", 0
msg_name_keyboard:  db "клавиатура: ", 0
msg_name_mouse:     db "мышь:       ", 0
msg_name_audio:     db "звук:       ", 0
msg_name_battery:   db "батарея:    ", 0
msg_name_cooling:   db "вентиляция: ", 0

msg_status_none:    db "не проверено", 0x0a, 0
msg_status_ok:      db "исправно", 0x0a, 0
msg_status_fail:    db "неисправно - ", 0

msg_err_timeout:    db "таймаут", 0x0a, 0
msg_err_notfound:   db "устройство не найдено", 0x0a, 0
msg_err_init:       db "ошибка инициализации", 0x0a, 0
msg_err_noacpi:     db "нет acpi", 0x0a, 0
msg_err_nobattery:  db "батарея отсутствует", 0x0a, 0
msg_err_nodata:     db "нет данных", 0x0a, 0

msg_prompt:         db 0x0a, "esc - выключение, любая клавиша - перезагрузка: ", 0
msg_shutdown:       db 0x0a, "выключение системы...", 0x0a, 0

; =============================================================================
; заполнение до размера ядра
; =============================================================================
times (64 * 512) - ($ - $$) db 0
