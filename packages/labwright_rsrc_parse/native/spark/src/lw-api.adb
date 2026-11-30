with Lw.Document;
with Lw.Inflate;

package body Lw.Api is

   use Lw.Tables;

   True_Word : constant U64 := 1;
   False_Word : constant U64 := 0;

   procedure Set (Output : in out Results; Target : Slot; Value : U64) is
   begin
      Output (Slot'Pos (Target)) := Value;
   end Set;

   procedure Report (Output : in out Results; Result : Status; Detail : U64) is
   begin
      Set (Output, Status_Slot, Status'Pos (Result));
      Set (Output, Detail_Slot, Detail);
   end Report;

   Storage_Unit_Bits : constant := 8;

   procedure Sizes (Output : in out Results) is
   begin
      Set (Output, Section_Row_Size_Slot, Section_Row'Object_Size / Storage_Unit_Bits);
      Set (Output, Pair_Size_Slot, Keyed.Pair'Object_Size / Storage_Unit_Bits);
      Set (Output, Plan_Size_Slot, Emit.Plan'Object_Size / Storage_Unit_Bits);
      Set (Output, Segment_Size_Slot, Emit.Segment'Object_Size / Storage_Unit_Bits);
   end Sizes;

   procedure Parse_Measure (File : Bytes; Output : in out Results) is
      H        : Container.Header;
      Count    : Offset := 0;
      Declared : Offset := 0;
      Result   : Status;
      Detail   : U64;
   begin
      Container.Read_Header (File, H, Result, Detail);
      if Result = Ok then
         Container.Count_Sections (File, H, Count, Declared, Result, Detail);
      end if;
      Set (Output, Section_Rows_Slot, U64 (Count));
      Set (Output, Inflated_Capacity_Slot, U64 (Declared));
      Report (Output, Result, Detail);
   end Parse_Measure;

   procedure Parse_Build
     (File : Bytes; Rows : in out Container.Section_Table; Inflated : in out Bytes; Output : in out Results)
   is
      H        : Container.Header;
      Count    : Offset;
      Used     : Offset;
      Result   : Status;
      Detail   : U64;
      L        : Document.Layout;
      Fits     : Boolean;
   begin
      Container.Read_Header (File, H, Result, Detail);
      if Result /= Ok then
         Report (Output, Result, Detail);
         return;
      end if;
      Container.Read_Sections (File, H, Rows, Count, Result, Detail);
      if Result /= Ok then
         Report (Output, Result, Detail);
         return;
      end if;
      if Count /= Rows'Length then
         Report (Output, Out_Of_Memory, 0);
         return;
      end if;
      Inflate.Inflate_Sections (File, Rows, Inflated, Used, Result);
      if Result /= Ok then
         Report (Output, Result, 0);
         return;
      end if;
      Document.Compute (Document.Parsed_Counts (H.Block_Count, Count), File'Length, Used, 0, L, Fits);
      if not Fits then
         Report (Output, Out_Of_Memory, 0);
         return;
      end if;
      Set (Output, Inflated_Length_Slot, U64 (Used));
      Set (Output, Block_Size_Slot, U64 (L.Size));
      Report (Output, Ok, 0);
   end Parse_Build;

   procedure Sections_Build
     (File     : Bytes;
      Inflated : Bytes;
      Loose    : Loose_Table;
      Rows     : in out Container.Section_Table;
      Output   : in out Results)
   is
      Arena_Length : Offset;
      L            : Document.Layout;
      Fits         : Boolean;
   begin
      if Rows'Length /= Loose'Length then
         Report (Output, Out_Of_Memory, 0);
         return;
      end if;
      for Row in Loose'Range loop
         Arena_Length := (if Loose (Row).Compressed /= 0 then Inflated'Length else File'Length);
         if Offset (Loose (Row).Stored_At) + Offset (Loose (Row).Stored_Len) > File'Length
           or else Offset (Loose (Row).Body_At) + Offset (Loose (Row).Body_Len) > Arena_Length
         then
            Report (Output, Bad_Section_Span, U64 (Row));
            return;
         end if;
         Rows (Row) :=
           (Tag        => Loose (Row).Tag,
            Index      => Loose (Row).Index,
            Sec_Rel    => Loose (Row).Sec_Rel,
            Stored_At  => Loose (Row).Stored_At,
            Stored_Len => Loose (Row).Stored_Len,
            Body_At    => Loose (Row).Body_At,
            Body_Len   => Loose (Row).Body_Len,
            Space      => Section_Space'Pos (Own),
            Compressed => (if Loose (Row).Compressed /= 0 then 1 else 0));
      end loop;
      Document.Compute (Document.Loose_Counts (Loose'Length), File'Length, Inflated'Length, 0, L, Fits);
      if not Fits then
         Report (Output, Out_Of_Memory, 0);
         return;
      end if;
      Set (Output, Block_Size_Slot, U64 (L.Size));
      Report (Output, Ok, 0);
   end Sections_Build;

   procedure Seal
     (File            : Bytes;
      Rows            : Container.Section_Table;
      Inflated        : Bytes;
      Inflated_Length : U64;
      Has_Container   : U64;
      Block           : in out Bytes;
      Output          : in out Results)
   is
      H      : Container.Header := (others => 0);
      Sealed : Boolean := False;
      Result : Status := Ok;
      Detail : U64 := 0;
   begin
      if Has_Container /= False_Word then
         Container.Read_Header (File, H, Result, Detail);
      end if;
      if Result = Ok and then Inflated_Length <= Max_Offset then
         Document.Seal
           (File, H, Has_Container /= False_Word, Rows, Inflated, Offset (Inflated_Length), Block, Sealed);
      end if;
      Set (Output, Done_Slot, (if Sealed then True_Word else False_Word));
      Report (Output, Result, Detail);
   end Seal;

   procedure Emit_Open (Doc : Bytes; Edits : Emit.Edit_Table; Payloads : Bytes; Output : in out Results) is
      V      : Document.View;
      Valid  : Boolean;
      Result : Status;
      Detail : U64;
   begin
      Emit.Check_Edits (Edits, Payloads'Length, Result, Detail);
      if Result /= Ok then
         Report (Output, Result, Detail);
         return;
      end if;
      Document.Open (Doc, V, Valid);
      if not Valid then
         Report (Output, No_Container, 0);
         return;
      end if;
      Set (Output, File_At_Slot, U64 (V.File_At));
      Set (Output, File_Length_Slot, U64 (V.File_Length));
      Set (Output, Sec_Rels_At_Slot, U64 (V.Sec_Rels_At));
      Set (Output, Own_Sections_Slot, U64 (V.Own));
      Set (Output, Segment_Capacity_Slot, U64 (Emit.Segment_Capacity (V.Own)));
      Report (Output, Ok, 0);
   end Emit_Open;

   procedure Emit_Measure (File : Bytes; Edits : Emit.Edit_Table; Output : in out Results) is
      L        : Container.Info_Layout;
      Capacity : Offset;
      Result   : Status;
      Detail   : U64;
   begin
      Container.Read_Info_Layout (File, L, Result, Detail);
      if Result /= Ok then
         Report (Output, Result, Detail);
         return;
      end if;
      Emit.Deflate_Capacity (Edits, Capacity, Result);
      Set (Output, Descriptor_Count_Slot, U64 (L.Descriptor_Count));
      Set (Output, Deflate_Capacity_Slot, U64 (Capacity));
      Report (Output, Result, 0);
   end Emit_Measure;

   procedure Emit_Plan
     (File        : Bytes;
      Sec_Rels    : Emit.U32_Table;
      Edits       : Emit.Edit_Table;
      Payloads    : Bytes;
      Flags       : U64;
      Sorted      : in out Keyed.Pairs;
      Order       : in out Keyed.Pairs;
      Edit_Plans  : in out Emit.Plans;
      Descriptors : in out Keyed.Pairs;
      Deflated    : in out Bytes;
      Pieces      : in out Emit.Segments;
      Output      : in out Results)
   is
      L      : Container.Info_Layout;
      Count  : Offset;
      Size   : Offset;
      Result : Status;
      Detail : U64;
   begin
      Container.Read_Info_Layout (File, L, Result, Detail);
      if Result /= Ok then
         Report (Output, Result, Detail);
         return;
      end if;
      Emit.Prepare
        (File, L, Sec_Rels, Edits, Payloads, Sorted, Order, Edit_Plans, Descriptors, Deflated, Result, Detail);
      if Result /= Ok then
         Report (Output, Result, Detail);
         return;
      end if;
      Emit.Plan_Segments
        (File,
         L,
         Sorted,
         Order,
         Edits,
         Edit_Plans,
         Descriptors,
         (Flags and Emit_Flag_Realign) /= 0,
         Pieces,
         Count,
         Size,
         Result,
         Detail);
      Set (Output, Segment_Count_Slot, U64 (Count));
      Set (Output, Block_Size_Slot, U64 (Size));
      Report (Output, Result, Detail);
   end Emit_Plan;

   procedure Emit_Fill
     (File        : Bytes;
      Payloads    : Bytes;
      Descriptors : Keyed.Pairs;
      Deflated    : Bytes;
      Pieces      : Emit.Segments;
      Block       : in out Bytes;
      Output      : in out Results)
   is
      L      : Container.Info_Layout;
      Filled : Boolean := False;
      Result : Status;
      Detail : U64;
   begin
      Container.Read_Info_Layout (File, L, Result, Detail);
      if Result = Ok then
         Emit.Fill (File, L, Payloads, Deflated, Descriptors, Pieces, Block, Filled);
      end if;
      Set (Output, Done_Slot, (if Filled then True_Word else False_Word));
      Report (Output, Result, Detail);
   end Emit_Fill;

end Lw.Api;
