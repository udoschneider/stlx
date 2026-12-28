/* Dropbear's options for stlx: a client for a 68000 with 4 MB.
 * tools/dropbear-build.sh copies this into the build directory, the only
 * place where Dropbear looks for it. One algorithm of each kind, all of them
 * in OpenSSH's defaults. The post-quantum key exchanges are off because
 * they take minutes on this CPU. */
#define DROPBEAR_SNTRUP761 0
#define DROPBEAR_MLKEM768 0
#define DROPBEAR_ECDH 0
#define DROPBEAR_DH_GROUP14_SHA256 0
#define DROPBEAR_DH_GROUP1 0
#define DROPBEAR_DH_GROUP1_CLIENTONLY 0
#define DROPBEAR_RSA 0
#define DROPBEAR_ECDSA 0
#define DROPBEAR_SK_KEYS 0
#define DROPBEAR_AES128 0
#define DROPBEAR_AES256 0
#define DROPBEAR_ENABLE_CTR_MODE 0
/* no listening, no agent, no fork without an MMU */
#define DROPBEAR_CLI_LOCALTCPFWD 0
#define DROPBEAR_CLI_REMOTETCPFWD 0
#define DROPBEAR_CLI_AGENTFWD 0
#define DROPBEAR_CLI_PROXYCMD 0
#define DROPBEAR_CLI_NETCAT 0
#define DROPBEAR_SFTPSERVER 0
/* Buffers of one or two pages: larger blocks run out next to a shell and sl0.
 * 7000 bytes are more than 3 s of a 19200 baud line. The second one also
 * limits a command given to ssh to about 4000 characters. */
#define DEFAULT_RECV_WINDOW 7000
#define TRANS_MAX_PAYLOAD_LEN 4000
