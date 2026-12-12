#ifndef TORRENTCAPITAL_ENGINE_H
#define TORRENTCAPITAL_ENGINE_H
// Thread-safe. UTF-8 JSON input; caller frees each response exactly once.
char *torrentcapital_call(const char *input);
void torrentcapital_free(char *response);
#endif
