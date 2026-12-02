with Lw.Heaps;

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
with
  Pure,
  Always_Terminates,
  Pre  => Scratch'Length = File'Length and then B'Length = File'Length,
  Post =>
    Cell_Count <= S'Length
    and then Byte_Count <= Pool'Length
    and then (if Parsed = Ok then Root < Cell_Count and then Emitted = Ok and then B = File);
