.section .text.init, "ax", @progbits


.globl _entry
.globl _start
.type _entry, @function


_entry:
_start:
    # Initialize global pointer.
    .option push
    .option norelax
    la gp, __global_pointer$
    .option pop


    # Initialize stack pointer.
    la sp, __stack_top


#ifdef BUILD_SPIKE
    # Initialize machine trap vector.
    # This block is compiled only for Spike.
    la t0, trap_handler
    csrw mtvec, t0
#endif


    # Clear BSS.
    la t0, __bss_start
    la t1, __bss_end


1:
    bgeu t0, t1, 2f
    sd zero, 0(t0)
    addi t0, t0, 8
    j 1b


2:
    # Call main.
    call main


3:
    j 3b


.size _entry, .-_entry




#ifdef BUILD_SPIKE


# ------------------------------------------------------------
# Spike-only machine-mode trap handler
#
# t0 = mcause
# t1 = mepc
# t2 = mtval
#
# Intentionally stops here for debugging.
# ------------------------------------------------------------


.align 2
.globl trap_handler
.type trap_handler, @function


trap_handler:
    csrr t0, mcause
    csrr t1, mepc
    csrr t2, mtval


4:
    j 4b


.size trap_handler, .-trap_handler


#endif



