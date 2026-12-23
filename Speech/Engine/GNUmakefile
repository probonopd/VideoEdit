# Builds SpeechEngine/, what the recognition runs with: the helper program
# speech-helper and one library with the arithmetic for each kind of
# processor; the helper takes the best one that works when it starts. Plain
# make, no GNUstep. whisper.cpp is in ../ThirdParty, nothing is fetched.
#
#   make            ../SpeechEngine
#   make clean
#
# Upstream uses CMake, which would be one more program needed for building;
# the lists below are those of its CMakeLists.txt files, see ../README.md.

ifeq ($(origin CC),default)
CC = cc
endif
ifeq ($(origin CXX),default)
CXX = c++
endif

WHISPER = ../ThirdParty/whisper.cpp
GGML = $(WHISPER)/ggml/src
CPU = $(GGML)/ggml-cpu
OBJ = ../obj/engine
OUT = ../SpeechEngine

WHISPER_VERSION = 1.9.6
WHISPER_COMMIT = 96ec4d9
GGML_VERSION = 1.0.0

SYSTEM := $(shell uname -s)
MACHINE := $(shell $(CC) -dumpmachine 2>/dev/null)

INCLUDES = -I. -I$(OBJ) -I$(WHISPER)/include -I$(WHISPER)/src \
	-I$(WHISPER)/ggml/include -I$(GGML) -I$(CPU)
DEFINES = -DNDEBUG -DGGML_BACKEND_DL -DGGML_BACKEND_SHARED -DGGML_SHARED \
	-DWHISPER_VERSION='"$(WHISPER_VERSION)"'
ifeq ($(SYSTEM),Linux)
DEFINES += -D_GNU_SOURCE
DL_LIBS = -ldl
endif
ifeq ($(SYSTEM),FreeBSD)
DEFINES += -D__BSD_VISIBLE
endif
ifeq ($(SYSTEM),OpenBSD)
DEFINES += -D_BSD_SOURCE
endif

# The files of others are kept as they are, so their warnings are theirs.
C_FLAGS = -std=gnu11 -O3 -fPIC -w $(DEFINES) $(INCLUDES)
CXX_FLAGS = -std=gnu++17 -O3 -fPIC -w $(DEFINES) $(INCLUDES)
OWN_FLAGS = -std=gnu++17 -O2 -fPIC -Wall -Wextra $(DEFINES) $(INCLUDES)

OWN = $(patsubst %.cpp,$(OBJ)/%.o,$(wildcard *.cpp))
BASE = $(addprefix $(OBJ)/,ggml.o ggml-alloc.o ggml-quants.o ggml-backend.o \
	ggml-backend-meta.o ggml-backend-dl.o ggml-backend-reg.o \
	ggml-threading.o gguf.o whisper.o whisper-aneforge.o)

#
# The kinds of processors. The name is part of the file name, the features
# are the ones its code uses; it says itself whether the processor has them.
#
ifneq ($(filter x86_64% amd64% i386% i486% i586% i686%,$(MACHINE)),)
ARCH = x86
VARIANTS = x64 sse42 avx avx2 avx512
sse42_FLAGS = -msse4.2 -DGGML_SSE42
avx_FLAGS = $(sse42_FLAGS) -mavx -DGGML_AVX
avx2_FLAGS = $(avx_FLAGS) -mavx2 -mfma -mf16c -mbmi2 \
	-DGGML_AVX2 -DGGML_FMA -DGGML_F16C -DGGML_BMI2
avx512_FLAGS = $(avx2_FLAGS) -mavx512f -mavx512cd -mavx512vl -mavx512dq \
	-mavx512bw -mavx512vnni -mavx512vbmi \
	-DGGML_AVX512 -DGGML_AVX512_VNNI -DGGML_AVX512_VBMI
endif
ifneq ($(filter aarch64% arm64%,$(MACHINE)),)
ARCH = arm
VARIANTS = armv8 dotprod i8mm
dotprod_FLAGS = -march=armv8.2-a+dotprod+fp16 -DGGML_USE_DOTPROD \
	-DGGML_USE_FP16_VECTOR_ARITHMETIC
i8mm_FLAGS = -march=armv8.6-a+dotprod+fp16+i8mm -DGGML_USE_DOTPROD \
	-DGGML_USE_FP16_VECTOR_ARITHMETIC -DGGML_USE_MATMUL_INT8
endif
# Any other machine: one library in plain C and C++, taken without a question.
ifeq ($(ARCH),)
VARIANTS = generic
generic_FLAGS = -DGGML_CPU_GENERIC
endif

CPU_FILES = ggml-cpu ggml-cpu-cxx quants repack traits hbm binary-ops \
	unary-ops vec ops amx/amx amx/mmq tiled/tiled tiled/tiled-kernel \
	llamafile/sgemm
ifneq ($(ARCH),)
CPU_FILES += arch/$(ARCH)/quants arch/$(ARCH)/repack arch/$(ARCH)/cpu-feats
endif

library = $(OUT)/libggml-cpu$(if $(ARCH),-$(1)).so
LIBRARIES = $(foreach v,$(VARIANTS),$(call library,$(v)))

all: $(OUT)/speech-helper $(LIBRARIES) $(OUT)/speech-or-not.bin \
	$(OUT)/LICENSE.whisper.cpp $(OUT)/LICENSE.silero-vad

# The libraries take what they need of ggml from the helper that loads them.
$(OUT)/speech-helper: $(OWN) $(BASE)
	@mkdir -p $(OUT)
	$(CXX) -o $@.new $(OWN) $(BASE) -Wl,--export-dynamic $(DL_LIBS) \
	  -lpthread -lm -s
	@mv $@.new $@

$(OUT)/speech-or-not.bin: ../ThirdParty/silero-vad/ggml-silero-v6.2.0.bin
	@mkdir -p $(OUT)
	cp $< $@

$(OUT)/LICENSE.%: ../ThirdParty/%/LICENSE
	@mkdir -p $(OUT)
	cp $< $@

VERSION_H = $(OBJ)/ggml-version.h
$(VERSION_H): GNUmakefile
	@mkdir -p $(OBJ)
	printf '#define GGML_VERSION "$(GGML_VERSION)"\n#define GGML_COMMIT "$(WHISPER_COMMIT)"\n' >$@

$(OWN): $(OBJ)/%.o: %.cpp GNUmakefile $(VERSION_H)
	$(CXX) $(OWN_FLAGS) -MMD -c $< -o $@
$(OBJ)/whisper.o: $(WHISPER)/src/whisper.cpp GNUmakefile $(VERSION_H)
	$(CXX) $(CXX_FLAGS) -MMD -c $< -o $@
$(OBJ)/whisper-aneforge.o: $(WHISPER)/src/aneforge/whisper-aneforge.cpp GNUmakefile $(VERSION_H)
	$(CXX) $(CXX_FLAGS) -MMD -c $< -o $@
$(OBJ)/%.o: $(GGML)/%.c GNUmakefile $(VERSION_H)
	$(CC) $(C_FLAGS) -MMD -DGGML_BUILD -c $< -o $@
$(OBJ)/%.o: $(GGML)/%.cpp GNUmakefile $(VERSION_H)
	$(CXX) $(CXX_FLAGS) -MMD -DGGML_BUILD -c $< -o $@

# The question whether a processor has the features must itself be asked
# without using them.
define variant_rules
$(1)_OBJECTS = $$(patsubst %,$$(OBJ)/$(1)/%.o,$$(CPU_FILES))
$$(call library,$(1)): $$($(1)_OBJECTS)
	@mkdir -p $$(OUT)
	$$(CXX) -shared -o $$@.new $$($(1)_OBJECTS) -lpthread -lm -s
	@mv $$@.new $$@
$$(OBJ)/$(1)/ggml-cpu-cxx.o: $$(CPU)/ggml-cpu.cpp GNUmakefile $$(VERSION_H)
	@mkdir -p $$(@D)
	$$(CXX) $$(CXX_FLAGS) $$(CPU_DEFINES) $$($(1)_FLAGS) -MMD -c $$< -o $$@
$$(OBJ)/$(1)/%/cpu-feats.o: $$(CPU)/%/cpu-feats.cpp GNUmakefile $$(VERSION_H)
	@mkdir -p $$(@D)
	$$(CXX) $$(CXX_FLAGS) $$(CPU_DEFINES) $$(filter-out -m%,$$($(1)_FLAGS)) -MMD -c $$< -o $$@
$$(OBJ)/$(1)/ggml-cpu.o: $$(CPU)/ggml-cpu.c Patience.h GNUmakefile $$(VERSION_H)
	@mkdir -p $$(@D)
	$$(CC) $$(C_FLAGS) $$(CPU_DEFINES) $$($(1)_FLAGS) -include Patience.h -MMD -c $$< -o $$@
$$(OBJ)/$(1)/%.o: $$(CPU)/%.c GNUmakefile $$(VERSION_H)
	@mkdir -p $$(@D)
	$$(CC) $$(C_FLAGS) $$(CPU_DEFINES) $$($(1)_FLAGS) -MMD -c $$< -o $$@
$$(OBJ)/$(1)/%.o: $$(CPU)/%.cpp GNUmakefile $$(VERSION_H)
	@mkdir -p $$(@D)
	$$(CXX) $$(CXX_FLAGS) $$(CPU_DEFINES) $$($(1)_FLAGS) -MMD -c $$< -o $$@
endef
CPU_DEFINES = -DGGML_BACKEND_BUILD -DGGML_USE_LLAMAFILE -DGGML_USE_CPU_REPACK
$(foreach v,$(VARIANTS),$(eval $(call variant_rules,$(v))))

-include $(wildcard $(OBJ)/*.d $(OBJ)/*/*.d $(OBJ)/*/*/*.d $(OBJ)/*/*/*/*.d)

clean:
	rm -rf ../obj/engine ../SpeechEngine

.PHONY: all clean
.DELETE_ON_ERROR:
