with Lw.Container;
with Lw.Keyed;
with Lw.Octets;
with Lw.Tables;

package Lw.Emit with
  Always_Terminates
is

   use type Lw.Tables.Status;

   Alignment : constant := 4;
   Bytes_Header_Size : constant := 8;

   Plan_Deflated : constant U64 := 2 ** 0;
   Plan_Used : constant U64 := 2 ** 1;

   type Plan is record
      Source_At : I64;
      Length    : I64;
      Flags     : U64;
   end record;

   type Plan_Array is array (Position range <>) of Plan;

   subtype Plans is Plan_Array with
     Predicate => Plans'First = 0;

   subtype Edit_Table is Tables.Edits with
     Predicate => Edit_Table'First = 0;

   type U32_Array is array (Position range <>) of U32;

   subtype U32_Table is U32_Array with
     Predicate => U32_Table'First = 0;

   procedure Check_Edits (Edits : Edit_Table; Payloads_Length : Offset; Result : out Tables.Status; Detail : out U64);

   Max_Deflate_Capacity : constant := 2 ** 60;
   Max_Padding : constant := Alignment - 1;

   procedure Deflate_Capacity (Edits : Edit_Table; Capacity : out Offset; Result : out Tables.Status) with
     Post => Capacity <= Max_Deflate_Capacity;

   function Block_Capacity
     (File_Length : Offset; Sections : Offset; Payloads_Length : Offset; Deflated : Offset) return Offset
   is (Bytes_Header_Size
       + Offset'Min
           (File_Length
            + Max_Padding * Sections
            + Offset'Min (Payloads_Length, Tables.Max_File_Bytes)
            + Deflated,
            Tables.Max_File_Bytes))
   with
     Pre =>
       File_Length <= Tables.Max_File_Bytes and then Sections <= U32_Last and then Deflated <= Max_Deflate_Capacity;

   procedure Prepare
     (File        : Bytes;
      L           : Container.Info_Layout;
      Sec_Rels    : U32_Table;
      Edits       : Edit_Table;
      Payloads    : Bytes;
      Sorted      : in out Keyed.Pairs;
      Order       : in out Keyed.Pairs;
      Edit_Plans  : in out Plans;
      Descriptors : in out Keyed.Pairs;
      Deflated    : in out Bytes;
      Result      : out Tables.Status;
      Detail      : out U64)
   with
     Pre => Container.Valid_Layout (File, L);

   Segment_Gap : constant U32 := 0;
   Segment_Padding : constant U32 := 1;
   Segment_Stored : constant U32 := 2;
   Segment_Payload : constant U32 := 3;
   Segment_Deflated : constant U32 := 4;

   type Segment is record
      Source_At : I64;
      Length    : I64;
      Sec_Rel   : U32;
      Kind      : U32;
   end record;

   type Segment_Array is array (Position range <>) of Segment;

   subtype Segments is Segment_Array with
     Predicate => Segments'First = 0;

   Segments_Per_Section : constant := 3;

   function Carries_Section (Piece : Segment) return Boolean is (Piece.Kind >= Segment_Stored);

   function From_File (Piece : Segment) return Boolean is
     (Piece.Kind in Segment_Gap | Segment_Stored
      and then Piece.Source_At in 0 .. Tables.Max_File_Bytes
      and then Piece.Length in 0 .. Tables.Max_File_Bytes);

   function First_At (Piece : Segment) return I64 is
     (Piece.Source_At - (if Carries_Section (Piece) then Container.Word_Size else 0))
   with Pre => From_File (Piece);

   function End_At (Piece : Segment) return Offset is (Piece.Source_At + Piece.Length) with
     Pre => From_File (Piece);

   function Tiles_Data
     (File : Bytes; L : Container.Info_Layout; Pieces : Segments; Count : Offset) return Boolean
   is (Count <= Pieces'Length
       and then (for all I in 0 .. Count - 1 => From_File (Pieces (I)))
       and then
         (for all I in 0 .. Count - 1 =>
            First_At (Pieces (I)) = (if I = 0 then L.Data_Offset else End_At (Pieces (I - 1)))
            and then End_At (Pieces (I)) <= L.Info_At
            and then
              (if Carries_Section (Pieces (I))
               then
                 Offset (Pieces (I).Sec_Rel) = First_At (Pieces (I)) - L.Data_Offset
                 and then Pieces (I).Length = Octets.Word (File, First_At (Pieces (I)))))
       and then (if Count = 0 then L.Info_At = L.Data_Offset else End_At (Pieces (Count - 1)) = L.Info_At))
   with Ghost, Pre => Container.Valid_Layout (File, L);

   function Agrees_At (File : Bytes; Block : Bytes; At_Offset : Offset) return Boolean is
     (At_Offset in Container.Data_Size_At .. Container.Data_Size_At + Container.Word_Size - 1
      or else Block (Bytes_Header_Size + At_Offset) = File (At_Offset))
   with Ghost, Pre => At_Offset < File'Length and then File'Length <= Block'Length - Bytes_Header_Size;

   function Agrees (File : Bytes; Block : Bytes; From : Offset; To : Offset) return Boolean is
     (for all K in From .. To - 1 => Agrees_At (File, Block, K))
   with Ghost, Pre => To <= File'Length and then File'Length <= Block'Length - Bytes_Header_Size;

   function Identical (File : Bytes; Block : Bytes) return Boolean is
     (for all K in File'Range => Block (Bytes_Header_Size + K) = File (K))
   with Ghost, Pre => File'Length <= Block'Length - Bytes_Header_Size;

   function Canonical (File : Bytes; L : Container.Info_Layout) return Boolean is
     (Octets.Word (File, Container.Data_Size_At) = L.Info_At - L.Data_Offset)
   with Ghost, Pre => Container.Valid_Layout (File, L);

   function Segment_Capacity (Sections : Offset) return Offset is (Segments_Per_Section * Sections + 1) with
     Pre => Sections <= U32_Last;

   procedure Plan_Segments
     (File        : Bytes;
      L           : Container.Info_Layout;
      Sorted      : Keyed.Pairs;
      Order       : Keyed.Pairs;
      Edits       : Edit_Table;
      Edit_Plans  : in out Plans;
      Descriptors : Keyed.Pairs;
      Realign     : Boolean;
      Pieces      : in out Segments;
      Count       : out Offset;
      Size        : out Offset;
      Result      : out Tables.Status;
      Detail      : out U64)
   with
     Pre  => Container.Valid_Layout (File, L),
     Post =>
       Count <= Pieces'Length
       and then (if Result = Tables.Ok and then Order'Length = 0 then Tiles_Data (File, L, Pieces, Count));

   procedure Fill
     (File        : Bytes;
      L           : Container.Info_Layout;
      Payloads    : Bytes;
      Deflated    : Bytes;
      Descriptors : Keyed.Pairs;
      Pieces      : Segments;
      Block       : in out Bytes;
      Filled      : out Boolean)
   with
     Pre  => Container.Valid_Layout (File, L),
     Post =>
       (if Filled and then Tiles_Data (File, L, Pieces, Pieces'Length)
        then
          Block'Length = Bytes_Header_Size + File'Length
          and then Agrees (File, Block, 0, File'Length)
          and then Octets.Word (Block, Bytes_Header_Size + Container.Data_Size_At) = L.Info_At - L.Data_Offset
          and then (if Canonical (File, L) then Identical (File, Block)));

   procedure Write
     (File        : Bytes;
      L           : Container.Info_Layout;
      Sec_Rels    : U32_Table;
      Edits       : Edit_Table;
      Payloads    : Bytes;
      Realign     : Boolean;
      Sorted      : in out Keyed.Pairs;
      Order       : in out Keyed.Pairs;
      Edit_Plans  : in out Plans;
      Descriptors : in out Keyed.Pairs;
      Deflated    : in out Bytes;
      Pieces      : in out Segments;
      Block       : in out Bytes;
      Size        : out Offset;
      Filled      : out Boolean;
      Result      : out Tables.Status;
      Detail      : out U64)
   with
     Pre  => Container.Valid_Layout (File, L),
     Post =>
       (if Filled then Result = Tables.Ok and then Size <= Block'Length)
       and then
         (if Filled and then Edits'Length = 0
          then
            Size = Bytes_Header_Size + File'Length
            and then Agrees (File, Block, 0, File'Length)
            and then Octets.Word (Block, Bytes_Header_Size + Container.Data_Size_At) = L.Info_At - L.Data_Offset
            and then (if Canonical (File, L) then Identical (File, Block)));

end Lw.Emit;
