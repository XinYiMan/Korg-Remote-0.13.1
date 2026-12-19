# KorgRemoteSecurity

Primitive crittografiche (wrapper di CryptoLib4Pascal), certificati, liste di
revoca, prova di registrazione, archivio protetto delle chiavi. Dipende solo da
KorgRemoteCommon e dalle librerie di Xor-el in `thirdparty/`.
Documentazione: [`docs/SECURITY.md`](../../docs/SECURITY.md).

Test: `./build.sh` (24 test: vettori RFC 7748, 8032, 4231, 5869, 9106,
NIST SP 800-38A; certificati, revoca, registrazione, archivio chiavi),
`KR_DEBUG=1 ./build.sh` con range/overflow check e heaptrc.
