/* Board definitions for programs on the IS2202 core (DE10-Lite SoC).
   Peripherals are reached with core address 0x80000000 + system address;
   see hw/soc/README.md for the memory map. */
#ifndef IS2202_H
#define IS2202_H
#include <stdint.h>

#define SYS(addr) (0x80000000u | (addr))
#define REG(addr) (*(volatile unsigned *)SYS(addr))

#define LEDS REG(0x04000000)     /* 10 LEDs */
#define SWITCHES REG(0x04000010) /* 10 switches */
#define TIMER_BASE SYS(0x04000020)
#define UART_DATA REG(0x04000040)           /* JTAG UART data register */
#define UART_CTRL REG(0x04000044)           /* bits 31..16: write space */
#define HEX(n) REG(0x04000050 + 0x10 * (n)) /* 7-segment display n = 0..5 */
#define BUTTON REG(0x040000D0)
#define MUTEX REG(0x040000C0)          /* hardware mutex: owner << 16 | value */
#define DMA_BUFFER REG(0x04000100)     /* pixel DMA: write = swap request */
#define DMA_BACK REG(0x04000104)       /* back buffer address */
#define DMA_RESOLUTION REG(0x04000108) /* height << 16 | width */
#define DMA_STATUS REG(0x0400010C)     /* bit 0 = swap pending */
#define FRAMEBUFFER 0x02000000u        /* 320x240 RGB 3-3-2, one byte per pixel, consecutive */
#define FRAMEBUFFER2 0x02040000u
#define CORE_CLOCK_HZ 50000000u
#define TOHOST (*(volatile unsigned *)0x1FF0u) /* top of the scratchpad; the host can read it at 0x0C001FF0 */

static inline void uart_putc(char c)
{
   while (((UART_CTRL >> 16) & 0xFFFFu) == 0)
      ;
   UART_DATA = (unsigned char)c;
}
static inline void uart_puts(const char *s)
{
   while (*s)
      uart_putc(*s++);
}

/* Performance counters of the core (64-bit cycle and retired instructions) */
static inline uint32_t rdcycle(void)
{
   uint32_t v;
   __asm__ volatile("rdcycle %0" : "=r"(v));
   return v;
}
static inline uint32_t rdinstret(void)
{
   uint32_t v;
   __asm__ volatile("rdinstret %0" : "=r"(v));
   return v;
}
/* The number of this core (Lab 2, Assignment 2.1) */
static inline uint32_t hartid(void)
{
   uint32_t v;
   __asm__ volatile("csrr %0, mhartid" : "=r"(v));
   return v;
}

/* The hardware mutex, shared by all cores (Lab 2, Part 3). Its register
   (MUTEX) holds the owner in bits 31..16 and a value in bits 15..0. A write
   that sets a non-zero value only succeeds while the mutex is free (value 0)
   or already owned by the writer. */
static inline void mutex_lock(void)
{
   /* TODO (Lab 2, Assignment 3.2): take the mutex. Write this core's
      owner number (its hart ID, in bits 31..16) with a non-zero value to
      MUTEX, and repeat until MUTEX reads back as exactly that word. */

   uint32_t word = (hartid() << 16) | 1u; /* owner in bits 31..16, non-zero value */
   do
   {
      MUTEX = word; /* only succeeds if free or already ours */
   } while (MUTEX != word); /* repeat until it reads back as exactly that word */
   __asm__ volatile("" ::: "memory"); /* no memory access moves out of the lock */
}
static inline void mutex_unlock(void)
{
   __asm__ volatile("" ::: "memory"); /* no memory access moves out of the lock */
   /* TODO (Lab 2, Assignment 3.2): release the mutex by writing this
      core's owner number with the value 0. */
   MUTEX = hartid() << 16; /* our owner number, value 0 = free */
}

/* Written by is2202-run into every core's scratchpad before the cores start
   (Lab 2, Part 4): the number of cores of this run, whose hart IDs are
   0 .. NUM_CORES-1, and a number that is different for every run. */
#define NUM_CORES (*(volatile unsigned *)0x1FF4u)
#define RUN_ID (*(volatile unsigned *)0x1FF8u)

/* Barrier: returns when all NUM_CORES cores have called it. The state is
   in SDRAM, shared by the cores, and protected by the mutex: SYNC[0] is the
   run it belongs to, SYNC[1] counts the cores that have arrived, SYNC[2]
   is the generation, which the last core to arrive increments to release
   the others. The first core of a new run resets the state, so values left
   by an earlier (perhaps interrupted) run do no harm. */
#define SYNC ((volatile uint32_t *)SYS(0x01F00000))
static inline void barrier(void)
{
   /* TODO (Lab 2, Assignment 3.2): implement the barrier described above.
      Under the mutex: if SYNC[0] is not RUN_ID, this is the first barrier
      of the run, so set SYNC[0] = RUN_ID and clear SYNC[1] and SYNC[2].
      Remember the generation SYNC[2] and count this core in SYNC[1]; the
      last core to arrive (SYNC[1] reaches NUM_CORES) clears SYNC[1] and
      increments SYNC[2]. After releasing the mutex, wait until SYNC[2] is
      no longer the generation you remembered. */

   uint32_t gen;

   mutex_lock(); // only one core accesses at a time
   if (SYNC[0] != RUN_ID)
   {
      SYNC[0] = RUN_ID;
      SYNC[1] = 0;
      SYNC[2] = 0;
   }

   gen = SYNC[2];
   SYNC[1]++;

   if (SYNC[1] == NUM_CORES)
   {
      SYNC[1] = 0;
      SYNC[2] = gen + 1;
   }

   mutex_unlock();
   while (SYNC[2] == gen)
   {
      /* loop until the gen changes */
   }

   __asm__ volatile("" ::: "memory"); /* no memory access moves across the barrier */
}

/* Print an unsigned number in decimal on the JTAG UART */
static inline void uart_putu(uint32_t v)
{
   char buf[11];
   int n = 0;
   do
   {
      buf[n++] = '0' + v % 10;
      v /= 10;
   } while (v);
   while (n)
      uart_putc(buf[--n]);
}

static inline uint8_t rgb332(int r, int g, int b) /* 0..255 each */
{
   return (uint8_t)(((r >> 5) << 5) | ((g >> 5) << 2) | (b >> 6));
}

/* Make the pixel DMA display the buffer at sys_addr, from the next frame on.
   A swap request that arrives while the DMA idles at a frame start (during
   vertical blanking) is dropped although the status bit reads as done, so
   the front buffer register is checked and the request repeated if needed. */
static inline void vga_swap_to(unsigned sys_addr)
{
   do
   {
      DMA_BACK = sys_addr;
      DMA_BUFFER = 1;
      while (DMA_STATUS & 1)
         ;
   } while (DMA_BUFFER != sys_addr);
}

/* Every program defines this; crt0 calls it, stores the result at the top
   of the scratchpad and stops the core with EBREAK. */
uint32_t bench(void);
#endif