FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive
ENV TZ=Asia/Taipei

# --------------------------------------------------
# CV-Wally source
# --------------------------------------------------
COPY third_party/cvw /opt/cvw

# --------------------------------------------------
# Project-specific toolchain installation
# --------------------------------------------------
ENV WALLY=/opt/cvw
ENV RISCV=/opt/riscv

COPY docker/install-toolchain.sh /opt/install-toolchain.sh

RUN bash /opt/install-toolchain.sh --clean

# --------------------------------------------------
# Project environment
# --------------------------------------------------
ENV RISCV_PREFIX=/opt/riscv/bin/riscv64-unknown-elf-
ENV SPIKE=/opt/riscv/bin/spike

ENV PATH="/opt/riscv/bin:/opt/cvw/bin:${PATH}"

WORKDIR /workspace

CMD ["/bin/bash"]