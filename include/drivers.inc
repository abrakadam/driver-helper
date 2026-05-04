; =============================================================================
; drivers.inc - заголовочный файл с константами и структурами для драйверов
; используется ядрами 32 и 64 бит
; =============================================================================

; =============================================================================
; статусы устройств
; =============================================================================
status_not_tested   equ 0
status_ok           equ 1
status_error        equ 2
status_warning      equ 3

; =============================================================================
; коды ошибок
; =============================================================================
err_none            equ 0
err_timeout         equ 1
err_not_found       equ 2
err_init_failed     equ 3
err_no_acpi         equ 4
err_no_battery      equ 5
err_no_data         equ 6
err_io_error        equ 7

; =============================================================================
; идентификаторы устройств
; =============================================================================
dev_display         equ 1
dev_keyboard        equ 2
dev_mouse           equ 3
dev_audio           equ 4
dev_battery         equ 5
dev_cooling         equ 6

; =============================================================================
; порты ввода/вывода
; =============================================================================
; пик (programmable interrupt controller)
pic1_command        equ 0x20
pic1_data           equ 0x21
pic2_command        equ 0xa0
pic2_data           equ 0xa1

; клавиатура
kb_data_port        equ 0x60
kb_status_port      equ 0x64
kb_command_port     equ 0x64

; мышь (ps/2 aux)
mouse_data_port     equ 0x60
mouse_status_port   equ 0x64
mouse_command_port  equ 0x64

; vga
vga_crtc_index_port equ 0x3d4
vga_crtc_data_port  equ 0x3d5
vga_mode_port       equ 0x3c0
vga_status_port     equ 0x3da

; динамик
speaker_control     equ 0x61
pit_control         equ 0x43
pit_channel2        equ 0x42

; pci
pci_config_addr     equ 0xcf8
pci_config_data     equ 0xcfc

; acpi (фиксированные порты - реальные адреса извлекаются из таблиц)
acpi_pm1a_evt_blk   equ 0x0000  ; заполняется из fadt
acpi_pm1b_evt_blk   equ 0x0000
acpi_pm1a_cnt_blk   equ 0x0004
acpi_pm1b_cnt_blk   equ 0x0004
acpi_pm2_cnt_blk    equ 0x0000
acpi_pm_tmr_blk     equ 0x0008

; smbus
smbus_base_port     equ 0x0000  ; определяется через pci
smbus_host_status   equ 0x00
smbus_host_control  equ 0x02
smbus_host_command  equ 0x03
smbus_host_address  equ 0x04
smbus_host_data0    equ 0x05
smbus_host_data1    equ 0x06

; =============================================================================
; классы pci
; =============================================================================
pci_class_none          equ 0x00
pci_class_storage        equ 0x01
pci_class_network        equ 0x02
pci_class_display        equ 0x03
pci_class_multimedia     equ 0x04
pci_class_memory         equ 0x05
pci_class_bridge         equ 0x06
pci_class_communication  equ 0x07
pci_class_system         equ 0x08
pci_class_input          equ 0x09
pci_class_docking        equ 0x0a
pci_class_processor      equ 0x0b
pci_class_serial         equ 0x0c
pci_class_wireless       equ 0x0d
pci_class_intelligent    equ 0x0e
pci_class_satellite      equ 0x0f
pci_class_encryption     equ 0x10
pci_class_signal         equ 0x11

; подклассы мультимедиа
pci_subclass_audio      equ 0x01
pci_subclass_hdaudio    equ 0x03

; =============================================================================
; acpi сигнатуры
; =============================================================================
acpi_sig_rsdp         equ 0x2052545020445352  ; "rsd ptr "
acpi_sig_rsdt         equ 0x54445352            ; "rsdt"
acpi_sig_xsdt         equ 0x54445358            ; "xsdt"
acpi_sig_fadt         equ 0x54444146            ; "fadt"
acpi_sig_dsdt         equ 0x54445344            ; "dsdt"
acpi_sig_ssdt         equ 0x54445353            ; "ssdt"
acpi_sig_madt         equ 0x43495041            ; "apic" (madt)
acpi_sig_sbdt         equ 0x53425344            ; "smbios"

; =============================================================================
; структуры данных
; =============================================================================

; структура результата теста (16 байт)
struc test_result
    .device_id:     resb 1      ; идентификатор устройства (1-6)
    .status:        resb 1      ; статус: 0=нет, 1=ок, 2=ошибка
    .error_code:    resb 1      ; код ошибки
    .reserved1:     resb 1      ; зарезервировано
    .data_dword1:   resd 1      ; дополнительные данные 1
    .data_dword2:   resd 1      ; дополнительные данные 2
    .data_dword3:   resd 1      ; дополнительные данные 3
endstruc

; структура записи памяти e820 (24 байта)
struc memory_map_entry
    .base_low:      resd 1      ; базовый адрес (младшие 32 бита)
    .base_high:     resd 1      ; базовый адрес (старшие 32 бита)
    .length_low:    resd 1      ; длина (младшие 32 бита)
    .length_high:   resd 1      ; длина (старшие 32 бита)
    .type:          resd 1      ; тип: 1=usable, 2=reserved, 3=acpi reclaimable
endstruc

; структура pci device
struc pci_device
    .bus:           resb 1
    .device:        resb 1
    .function:      resb 1
    .class_code:    resb 1
    .subclass:      resb 1
    .prog_if:       resb 1
    .vendor_id:     resw 1
    .device_id:     resw 1
endstruc

; структура acpi rsdp (20 байт для версии 1.0, 24 для 2.0+)
struc acpi_rsdp
    .signature:     resq 1      ; "rsd ptr "
    .checksum:     resb 1      ; контрольная сумма
    .oem_id:       resb 6      ; oem идентификатор
    .revision:     resb 1      ; версия (0=1.0, 2=2.0)
    .rsdt_addr:    resd 1      ; адрес rsdt
    ; для версии 2.0+:
    .length:       resd 1      ; длина структуры
    .xsdt_addr:    resq 1      ; адрес xsdt (64-бит)
    .ext_checksum: resb 1      ; расширенная контрольная сумма
    .reserved:     resb 3      ; зарезервировано
endstruc

; структура acpi sdt header
struc acpi_sdt_header
    .signature:     resd 1      ; сигнатура таблицы
    .length:        resd 1      ; длина таблицы
    .revision:      resb 1      ; версия
    .checksum:      resb 1      ; контрольная сумма
    .oem_id:        resb 6      ; oem идентификатор
    .oem_table_id:  resb 8      ; oem идентификатор таблицы
    .oem_revision:  resd 1      ; oem версия
    .creator_id:    resd 1      ; идентификатор создателя
    .creator_rev:   resd 1      ; версия создателя
endstruc

; =============================================================================
; константы для работы с видео
; =============================================================================
; атрибуты цветов vga text mode
color_black         equ 0x00
color_blue          equ 0x01
color_green         equ 0x02
color_cyan          equ 0x03
color_red           equ 0x04
color_magenta       equ 0x05
color_brown         equ 0x06
color_light_gray    equ 0x07
color_dark_gray     equ 0x08
color_light_blue    equ 0x09
color_light_green   equ 0x0a
color_light_cyan    equ 0x0b
color_light_red     equ 0x0c
color_light_magenta equ 0x0d
color_yellow        equ 0x0e
color_white         equ 0x0f

; макрос для создания атрибута цвета
; параметры: фон (4 бита), текст (4 бита)
%define make_attr(bg, fg) (((bg) << 4) | (fg))

; стандартные атрибуты
attr_default        equ make_attr(color_black, color_light_gray)
attr_highlight      equ make_attr(color_black, color_white)
attr_error          equ make_attr(color_black, color_light_red)
attr_success        equ make_attr(color_black, color_light_green)
attr_warning        equ make_attr(color_black, color_yellow)

; =============================================================================
; константы для клавиатуры
; =============================================================================
; специальные скан-коды (set 1)
sc_esc              equ 0x01
sc_1                equ 0x02
sc_2                equ 0x03
sc_3                equ 0x04
sc_4                equ 0x05
sc_5                equ 0x06
sc_6                equ 0x07
sc_7                equ 0x08
sc_8                equ 0x09
sc_9                equ 0x0a
sc_0                equ 0x0b
sc_minus            equ 0x0c
sc_equals           equ 0x0d
sc_backspace        equ 0x0e
sc_tab              equ 0x0f
sc_q                equ 0x10
sc_w                equ 0x11
sc_e                equ 0x12
sc_r                equ 0x13
sc_t                equ 0x14
sc_y                equ 0x15
sc_u                equ 0x16
sc_i                equ 0x17
sc_o                equ 0x18
sc_p                equ 0x19
sc_lbracket         equ 0x1a
sc_rbracket         equ 0x1b
sc_enter            equ 0x1c
sc_lctrl            equ 0x1d
sc_a                equ 0x1e
sc_s                equ 0x1f
sc_d                equ 0x20
sc_f                equ 0x21
sc_g                equ 0x22
sc_h                equ 0x23
sc_j                equ 0x24
sc_k                equ 0x25
sc_l                equ 0x26
sc_semicolon        equ 0x27
sc_apostrophe       equ 0x28
sc_grave            equ 0x29
sc_lshift           equ 0x2a
sc_backslash        equ 0x2b
sc_z                equ 0x2c
sc_x                equ 0x2d
sc_c                equ 0x2e
sc_v                equ 0x2f
sc_b                equ 0x30
sc_n                equ 0x31
sc_m                equ 0x32
sc_comma            equ 0x33
sc_period           equ 0x34
sc_slash            equ 0x35
sc_rshift           equ 0x36
sc_kp_star          equ 0x37
sc_lalt             equ 0x38
sc_space            equ 0x39
sc_capslock         equ 0x3a
sc_f1               equ 0x3b
sc_f2               equ 0x3c
sc_f3               equ 0x3d
sc_f4               equ 0x3e
sc_f5               equ 0x3f
sc_f6               equ 0x40
sc_f7               equ 0x41
sc_f8               equ 0x42
sc_f9               equ 0x43
sc_f10              equ 0x44
sc_numlock          equ 0x45
sc_scrolllock       equ 0x46
sc_kp_7             equ 0x47
sc_kp_8             equ 0x48
sc_kp_9             equ 0x49
sc_kp_minus         equ 0x4a
sc_kp_4             equ 0x4b
sc_kp_5             equ 0x4c
sc_kp_6             equ 0x4d
sc_kp_plus          equ 0x4e
sc_kp_1             equ 0x4f
sc_kp_2             equ 0x50
sc_kp_3             equ 0x51
sc_kp_0             equ 0x52
sc_kp_period        equ 0x53

; битовые флаги для статуса клавиатуры
kb_status_output_full   equ 0x01  ; буфер вывода полон (можно читать)
kb_status_input_full    equ 0x02  ; буфер ввода полон (нельзя писать)
kb_status_system        equ 0x04  ; системный флаг
kb_status_cmd_data      equ 0x08  ; команда/данные
kb_status_locked        equ 0x10  ; заблокировано
kb_status_aux_output    equ 0x20  ; вывод aux устройства (мыши)
kb_status_timeout       equ 0x40  ; таймаут
kb_status_parity_error  equ 0x80  ; ошибка чётности

; =============================================================================
; константы для мыши
; =============================================================================
mouse_cmd_reset         equ 0xff
mouse_cmd_resend        equ 0xfe
mouse_cmd_set_defaults  equ 0xf6
mouse_cmd_disable_data  equ 0xf5
mouse_cmd_enable_data   equ 0xf4
mouse_cmd_set_sample    equ 0xf3
mouse_cmd_set_remote    equ 0xf0
mouse_cmd_set_wrap      equ 0xee
mouse_cmd_read_id       equ 0xf2
mouse_cmd_set_stream    equ 0xea
mouse_cmd_status_req    equ 0xe9
mouse_cmd_set_resolution equ 0xe8
mouse_cmd_set_scalig    equ 0xe7

; =============================================================================
; константы для acpi
; =============================================================================
; типы сна acpi
acpi_sleep_s0           equ 0   ; рабочее состояние
acpi_sleep_s1           equ 1   ; остановка процессора
acpi_sleep_s2           equ 2   ; уведомление кэша
acpi_sleep_s3           equ 3   ; suspend to ram (str)
acpi_sleep_s4           equ 4   ; suspend to disk (hibernate)
acpi_sleep_s5           equ 5   ; soft off (выключение)

; флаги pm1 control
acpi_pm1_sleep_enable   equ 0x2000
acpi_pm1_sleep_type_mask equ 0x1c00

; =============================================================================
; макросы
; =============================================================================

; макрос для вывода строки через bios (16-bit режим)
%macro bios_print 1
    mov si, %1
    %%loop:
        lodsb
        test al, al
        jz %%done
        mov ah, 0x0e
        int 0x10
        jmp %%loop
    %%done:
%endmacro

; макрос для задержки
%macro delay_short 0
    push cx
    mov cx, 0xffff
    %%delay_loop:
        loop %%delay_loop
    pop cx
%endmacro

; макрос для ожидания готовности клавиатуры
%macro kb_wait_ready 0
    push cx
    mov cx, 10000
    %%wait:
        in al, kb_status_port
        test al, kb_status_input_full
        loopnz %%wait
    pop cx
%endmacro

; макрос для ожидания данных от клавиатуры
%macro kb_wait_data 0
    push cx
    mov cx, 10000
    %%wait:
        in al, kb_status_port
        test al, kb_status_output_full
        loopz %%wait
    pop cx
%endmacro

; =============================================================================
; адреса памяти
; =============================================================================
; стандартные адреса для компонентов системы

; vga text mode
vga_text_buffer         equ 0xb8000
vga_text_buffer_size    equ 0x8000      ; 32kb

; bios data area
bios_data_area          equ 0x400
bios_data_area_size     equ 0x100         ; 256 байт

; extended bios data area
ebda_segment            equ 0x40e         ; адрес сегмента ebda

; acpi rsdp search area
acpi_search_start       equ 0xe0000
acpi_search_end         equ 0xfffff

; smbios entry point
smbios_search_start     equ 0xf0000
smbios_search_end       equ 0xfffff

; =============================================================================
; стек и куча
; =============================================================================
; адреса стека для разных режимов
stack_top_real          equ 0x7c00      ; в real mode стек растёт вниз от boot sector
stack_top_stage2        equ 0x8000      ; stage2 стек
stack_top_protected     equ 0x90000     ; защищённый режим (512kb)
stack_top_long          equ 0x200000    ; long mode (2mb)
