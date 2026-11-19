/****************************************************************
 Author: Artur Podobas
 Description: Loads a program into the scratchpad of the IS2202
              RISC-V core and starts it, then either shows the
              JTAG UART console or waits for the core to stop.
              With --cores N (Lab 2, Part 3) the same program is
              loaded into cores 0..N-1 of a multi-core system, which
              are started one after the other; --wait then waits
              until all of them have stopped. --core K selects one
              core other than core 0.
              Before the cores start, every core gets the number of
              cores started (scratchpad word 0x1FF4, NUM_CORES in
              is2202.h) and a number that is new for every run (word
              0x1FF8, RUN_ID), and the hardware mutex is released if
              an earlier run left it taken (Lab 2, Part 4).

 Protocol (handled by the JTAG controller in the FPGA):
   byte 0      : 0 = read, 1 = write
   bytes 1..4  : address, little endian
   bytes 5..8  : length in bytes, little endian
   bytes 9..   : data (write only); reads return the bytes
 ****************************************************************/

#include "atlantic.h"
#include <assert.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

/* Core addresses as seen from the host (see hw/soc/README.md) */
#define CORE_SCRATCHPAD 0x0C000000u
#define CORE_SCRATCHPAD_BYTES 8192u
#define CORE_STRIDE (2 * CORE_SCRATCHPAD_BYTES)   /* core k at CORE_SCRATCHPAD + k*CORE_STRIDE */
#define CORE_BASE(k) (CORE_SCRATCHPAD + (unsigned)(k) * CORE_STRIDE)
#define CORE_STATUS(k) (CORE_BASE(k) + CORE_SCRATCHPAD_BYTES)
#define MAX_CORES 16
#define NUM_CORES_OFS (CORE_SCRATCHPAD_BYTES - 12)  /* 0x1FF4: number of cores started */
#define RUN_ID_OFS (CORE_SCRATCHPAD_BYTES - 8)      /* 0x1FF8: new for every run */
#define MUTEX_ADDR 0x040000C0u                      /* hardware mutex: owner << 16 | value */
#define STATUS_RUN 0x01
#define STATUS_RESET 0x02
#define MAX_PROGRAM_BYTES (CORE_SCRATCHPAD_BYTES - 16) /* tohost word at the top */

JTAGATLANTIC *atlantic;
static unsigned first_core = 0, num_cores = 1;   /* the cores used: first_core .. +num_cores-1 */

static void header(char *data, char cmd, unsigned adr, unsigned len) {
  data[0] = cmd;
  data[1] = adr & 0xff;
  data[2] = (adr >> 8) & 0xff;
  data[3] = (adr >> 16) & 0xff;
  data[4] = (adr >> 24) & 0xff;
  data[5] = len & 0xff;
  data[6] = (len >> 8) & 0xff;
  data[7] = (len >> 16) & 0xff;
  data[8] = (len >> 24) & 0xff;
}

/* Write len bytes from val to board address adr. */
void MM_upload(unsigned adr, const char *val, unsigned int len) {
  char *data = (char *)malloc(len + 9);
  header(data, 0x1, adr, len);
  memcpy(data + 9, val, len);

  int to_transfer = 9 + len;
  char *p = data;
  while (to_transfer > 0) {
    int ret = jtagatlantic_write(atlantic, p, to_transfer);
    jtagatlantic_flush(atlantic);
    if (ret < 0) {
      fprintf(stderr, "JTAG connection broken.\n");
      exit(1);
    }
    to_transfer -= ret;
    p += ret;
  }
  free(data);
}

/* Read len bytes from board address adr into val. */
void MM_download(unsigned adr, char *val, unsigned int len) {
  char data[9];
  header(data, 0x0, adr, len);
  int ret = jtagatlantic_write(atlantic, data, sizeof(data));
  assert(ret == sizeof(data));
  jtagatlantic_flush(atlantic);

  while (len != 0) {
    int left = jtagatlantic_bytes_available(atlantic);
    if (left > 0) {
      if ((unsigned)left > len)
        left = len;
      ret = jtagatlantic_read(atlantic, val, left);
      if (ret < 0) {
        fprintf(stderr, "JTAG connection broken.\n");
        exit(1);
      }
      val += ret;
      len -= ret;
    }
  }
}

/* Drop anything the board has sent so far (old console output). */
static void drain_uart(void) {
  int left = jtagatlantic_bytes_available(atlantic);
  if (left > 0) {
    char *buf = (char *)malloc(left);
    jtagatlantic_read(atlantic, buf, left);
    free(buf);
  }
}

static void write_status(unsigned core, char value) { MM_upload(CORE_STATUS(core), &value, 1); }

/* Load a RISC-V binary into the scratchpad and start the core. */
void load_riscv_program(const char *name, bool verify) {
  FILE *fp = fopen(name, "rb");
  if (fp == NULL) {
    fprintf(stderr, "No such file: %s\n", name);
    jtagatlantic_close(atlantic);
    exit(1);
  }

  fseek(fp, 0, SEEK_END);
  long code_size = ftell(fp);
  fseek(fp, 0, SEEK_SET);
  if (code_size > (long)MAX_PROGRAM_BYTES) {
    fprintf(stderr, "Binary '%s' is %ld bytes, the scratchpad holds at most %u.\n", name,
            code_size, MAX_PROGRAM_BYTES);
    jtagatlantic_close(atlantic);
    exit(1);
  }
  char *raw_code = (char *)malloc(code_size);
  assert(raw_code != NULL);
  if (fread(raw_code, 1, code_size, fp) != (size_t)code_size) {
    fprintf(stderr, "Could not read '%s'.\n", name);
    exit(1);
  }
  fclose(fp);
  fprintf(stderr, "Loaded binary '%s' with size %ld bytes.\n", name, code_size);

  unsigned last = first_core + num_cores;
  fprintf(stderr, num_cores > 1 ? "Stopping the cores.\n" : "Stopping the core.\n");
  for (unsigned k = first_core; k < last; k++)
    write_status(k, 0);
  drain_uart();

  for (unsigned k = first_core; k < last; k++) {
    fprintf(stderr, "Uploading to the scratchpad at 0x%08x: ", CORE_BASE(k));
    MM_upload(CORE_BASE(k), raw_code, code_size);
    fprintf(stderr, "complete.\n");

    if (verify) {
      char *back = (char *)malloc(code_size);
      MM_download(CORE_BASE(k), back, code_size);
      if (memcmp(raw_code, back, code_size) != 0) {
        fprintf(stderr, "Verification FAILED: the scratchpad does not match the binary.\n");
        exit(1);
      }
      fprintf(stderr, "Verified.\n");
      free(back);
    }
  }

  /* What the program needs to know about this run */
  unsigned run_id = ((unsigned)time(NULL) * 2654435761u) ^ ((unsigned)getpid() << 8) ^ 1u;
  for (unsigned k = first_core; k < last; k++) {
    MM_upload(CORE_BASE(k) + NUM_CORES_OFS, (const char *)&num_cores, 4);
    MM_upload(CORE_BASE(k) + RUN_ID_OFS, (const char *)&run_id, 4);
  }

  /* A run that was stopped while a core held the mutex leaves it taken:
     release it by writing the owner's number with value 0 */
  unsigned mutex;
  MM_download(MUTEX_ADDR, (char *)&mutex, 4);
  if ((mutex & 0xFFFF) != 0) {
    unsigned release = mutex & 0xFFFF0000u;
    MM_upload(MUTEX_ADDR, (const char *)&release, 4);
  }

  for (unsigned k = first_core; k < last; k++) {
    if (num_cores > 1 || k != 0)
      fprintf(stderr, "Starting core %u from address 0.\n", k);
    else
      fprintf(stderr, "Starting the core from address 0.\n");
    write_status(k, STATUS_RESET | STATUS_RUN);
  }
  free(raw_code);
}

/* Forward whatever console output is available; returns the byte count.
   Bytes 0 and 1 are status replies (possibly stale ones from an earlier
   poll) rather than program output and are dropped. */
static int forward_console(void) {
  int total = 0;
  int left = jtagatlantic_bytes_available(atlantic);
  while (left > 0) {
    char buf[256];
    int n = jtagatlantic_read(atlantic, buf, left > (int)sizeof(buf) ? (int)sizeof(buf) : left);
    if (n <= 0)
      break;
    for (int k = 0; k < n; k++)
      if (buf[k] != 0 && buf[k] != 1)
        fputc(buf[k], stdout);
    total += n;
    left -= n;
  }
  fflush(stdout);
  return total;
}

/* Poll the status registers until the cores stop themselves (EBREAK).
   The status reply shares the UART with the program's console output, so
   the register is only read after the console has been quiet for a while,
   the reply is awaited with a timeout, and a byte that is not a valid
   status value is treated as console output. */
static int wait_for_halt(unsigned timeout_s) {
  unsigned waited_ms = 0, quiet_ms = 0;
  unsigned core = first_core, last = first_core + num_cores;   /* polled in order */
  while (true) {
    if (forward_console() > 0)
      quiet_ms = 0;
    usleep(10000);
    waited_ms += 10;
    quiet_ms += 10;
    if (quiet_ms >= 200) {
      char data[9];
      header(data, 0x0, CORE_STATUS(core), 1);
      jtagatlantic_write(atlantic, data, sizeof(data));
      jtagatlantic_flush(atlantic);
      for (int t = 0; t < 50; t++) {              /* up to 500 ms for the reply */
        if (jtagatlantic_bytes_available(atlantic) > 0) {
          char c;
          if (jtagatlantic_read(atlantic, &c, 1) == 1) {
            if (c == 0 || c == 1) {
              if (c == 0) {
                if (num_cores > 1)
                  fprintf(stderr, "Core %u halted.\n", core);
                if (++core < last)
                  break;                          /* poll the next core */
                usleep(50000);
                forward_console();
                fprintf(stderr, num_cores > 1 ? "All cores halted.\n" : "Core halted.\n");
                return 0;
              }
              break;                              /* running, poll again later */
            }
            fputc(c, stdout);                     /* console byte, not the reply */
            fflush(stdout);
            quiet_ms = 0;
          }
        }
        usleep(10000);
        waited_ms += 10;
      }
      quiet_ms = 0;
    }
    if (timeout_s != 0 && waited_ms >= timeout_s * 1000) {
      fprintf(stderr, "Timeout: core %u still running after %u s.\n", core, timeout_s);
      return 2;
    }
  }
}

void usage() {
  fprintf(stderr,
          "Usage: ./is2202-run program.bin [OPTION]...\n\n"
          "Loads program.bin into the scratchpad of the IS2202 core, resets and\n"
          "starts the core, then shows the JTAG UART console.\n\n"
          "Optional arguments:\n"
          "  --wait            Poll the status register and exit when the core has\n"
          "                    stopped (EBREAK); console output is forwarded meanwhile\n"
          "  --timeout SEC     With --wait: give up after SEC seconds (default: no limit)\n"
          "  --verify          Read the scratchpad back and compare with the binary\n"
          "  --cores N         Load and start cores 0..N-1 of a multi-core system (the\n"
          "                    same program on each); --wait waits for all of them\n"
          "  --core K          Load and start core K only (default: core 0)\n"
          "  --cable \"USB-Blaster [3-2]\"   Select the cable\n");
}

int main(int argc, char *argv[]) {
  bool attempt_reboot = false;
  bool wait = false, verify = false;
  unsigned timeout_s = 0;
  char *binary_file_name = NULL;
  char *cable = NULL;

  for (int counter = 1; counter < argc; counter++) {
    if (strcmp(argv[counter], "--wait") == 0) {
      wait = true;
    } else if (strcmp(argv[counter], "--verify") == 0) {
      verify = true;
    } else if (strcmp(argv[counter], "--timeout") == 0 && counter + 1 < argc) {
      timeout_s = strtoul(argv[++counter], NULL, 0);
    } else if (strcmp(argv[counter], "--cores") == 0 && counter + 1 < argc) {
      num_cores = strtoul(argv[++counter], NULL, 0);
      first_core = 0;
    } else if (strcmp(argv[counter], "--core") == 0 && counter + 1 < argc) {
      first_core = strtoul(argv[++counter], NULL, 0);
      num_cores = 1;
    } else if (strcmp(argv[counter], "--cable") == 0 && counter + 1 < argc) {
      cable = argv[++counter];
    } else if (strncmp(argv[counter], "--", 2) == 0) {
      fprintf(stderr, "Unknown or incomplete option: %s\n", argv[counter]);
      usage();
      return 1;
    } else {
      binary_file_name = argv[counter];
    }
  }
  if (num_cores < 1 || first_core + num_cores > MAX_CORES) {
    fprintf(stderr, "Cores must be in 0..%d.\n", MAX_CORES - 1);
    return 1;
  }
  if (binary_file_name == NULL) {
    fprintf(stderr, "Please provide a binary file to upload.\n");
    usage();
    return 1;
  }

_main:;
  atlantic = jtagatlantic_open(cable, -1, -1, "is2202-run");
  if (!atlantic) {
    const char *err = show_err();
    if (!attempt_reboot && err != NULL && strcmp(err, "Cable not available") == 0) {
      fprintf(stderr, "Attempting to reboot jtagd...\n");
      system("killall jtagd > /dev/null");
      system("jtagd --user-start > /dev/null");
      attempt_reboot = true;
      goto _main;
    }
    return 1;
  }
  show_info(atlantic);
  jtagatlantic_flush(atlantic);

  load_riscv_program(binary_file_name, verify);

  int rc = 0;
  if (wait) {
    rc = wait_for_halt(timeout_s);
  } else {
    fprintf(stderr, "--> Starting console. Unplug the cable or press ^C to stop.\n");
    while (true) {
      int left = jtagatlantic_bytes_available(atlantic);
      if (left > 0) {
        char c;
        if (jtagatlantic_read(atlantic, &c, 1) == 1 && c != 0 && c != 1)
          fputc(c, stdout);               /* 0/1 are stale status replies */
        fflush(stdout);
      } else {
        usleep(1000);
      }
    }
  }
  jtagatlantic_close(atlantic);
  return rc;
}
