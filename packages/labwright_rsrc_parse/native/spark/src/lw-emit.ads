with Lw.Container;
with Lw.Keyed;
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
      Source_At : U64;
      Length    : U64;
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

   procedure Deflate_Capacity (Edits : Edit_Table; Capacity : out Offset; Result : out Tables.Status);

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
      Source_At : U64;
      Length    : U64;
      Sec_Rel   : U32;
      Kind      : U32;
   end record;

   type Segment_Array is array (Position range <>) of Segment;

   subtype Segments is Segment_Array with
     Predicate => Segments'First = 0;

   Segments_Per_Section : constant := 3;

   function Segment_Capacity (Own : Offset) return Offset is (Segments_Per_Section * Own + 1) with
     Pre => Own <= U32_Last;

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
     Post => Count <= Pieces'Length;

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
     Pre => Container.Valid_Layout (File, L);

end Lw.Emit;
