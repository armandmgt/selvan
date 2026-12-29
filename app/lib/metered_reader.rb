# Wraps a readable stream and reports the size of every chunk before handing it
# on, so a caller can stop an expansion part-way by raising from the block.
class MeteredReader
  def initialize(io, &on_read)
    @io = io
    @on_read = on_read
  end

  def read(length, buffer = nil)
    chunk = @io.read(length)
    @on_read.call(chunk.bytesize) if chunk
    return chunk unless buffer

    buffer.replace(chunk.to_s)
    buffer if chunk
  end
end
