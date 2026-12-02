with Lw.Images.Determined;
with Lw.Images.Reader;
with Lw.Images.Writer;

procedure Lw.Images.Round_Trip
  (File         : Bytes;
   S            : in out Store;
   Cell_Count   : out Offset;
   Pool         : in out Bytes;
   Byte_Count   : out Offset;
   Order        : in out Words;
   Sec_Rels     : in out Words;
   Name_Offsets : in out Words;
   Kids         : in out Store;
   Counts       : in out Heaps.Tally;
   Scratch      : in out Bytes;
   Root         : out Position;
   Parsed       : out Status;
   B            : in out Bytes;
   Emitted      : out Status)
is
begin
   Emitted := Malformed;
   Reader.Parse (File, S, Cell_Count, Pool, Byte_Count, Order, Sec_Rels, Name_Offsets, Kids, Counts, Scratch, Root, Parsed);
   if Parsed /= Ok then
      return;
   end if;
   Writer.Emit (S (0 .. Cell_Count - 1), Pool (0 .. Byte_Count - 1), Root, B, Sec_Rels, Name_Offsets, Emitted);
   Determined.Lemma_Image_Determined (S (0 .. Cell_Count - 1), Pool (0 .. Byte_Count - 1), Root, File, B);
end Lw.Images.Round_Trip;
