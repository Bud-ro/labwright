with Lw.Consistency;
with Lw.Document;
with Lw.Groups;
with Lw.Inflate;

package body Lw.Api is

   use Lw.Tables;

   True_Word : constant U64 := 1;
   False_Word : constant U64 := 0;

   procedure Set (Output : in out Results; Target : Slot; Value : U64) with
     Post => Output (Slot'Pos (Target)) = Value
   is
   begin
      Output (Slot'Pos (Target)) := Value;
   end Set;

   procedure Report (Output : in out Results; Result : Status; Detail : U64) with
     Post => Output (Slot'Pos (Detail_Slot)) = Detail
   is
   begin
      Set (Output, Status_Slot, Status'Pos (Result));
      Set (Output, Detail_Slot, Detail);
   end Report;

   procedure Refuse (Output : in out Results) is
   begin
      Set (Output, Done_Slot, False_Word);
      Report (Output, Internal_Fault, Fault'Pos (Bad_Counts));
   end Refuse;

   Storage_Unit_Bits : constant := 8;

   procedure Sizes (Output : in out Results) is
   begin
      Set (Output, Section_Row_Size_Slot, Section_Rows'Component_Size / Storage_Unit_Bits);
      Set (Output, Pair_Size_Slot, Keyed.Pair_Array'Component_Size / Storage_Unit_Bits);
      Set (Output, Plan_Size_Slot, Emit.Plan_Array'Component_Size / Storage_Unit_Bits);
      Set (Output, Segment_Size_Slot, Emit.Segment_Array'Component_Size / Storage_Unit_Bits);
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
         Report (Output, Internal_Fault, Fault'Pos (Bad_Counts));
         return;
      end if;
      Inflate.Inflate_Sections (File, Rows, Inflated, Used, Result);
      if Result /= Ok then
         Report (Output, Result, 0);
         return;
      end if;
      Document.Compute (Document.Counts (1, H.Block_Count, Count, Heap.No_Rows), File'Length, Used, 0, L, Fits);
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
         Report (Output, Internal_Fault, Fault'Pos (Bad_Counts));
         return;
      end if;
      if File'Length > Max_File_Bytes or else Inflated'Length > Max_Inflated_Bytes then
         Report (Output, Too_Large, 0);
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
           (Tag         => Loose (Row).Tag,
            Index       => Loose (Row).Index,
            Section_Id  => 0,
            Name_Offset => Container.Unnamed,
            Name_At     => 0,
            Name_Len    => 0,
            Word16      => 0,
            Sec_Rel     => Loose (Row).Sec_Rel,
            Stored_At   => Loose (Row).Stored_At,
            Stored_Len  => Loose (Row).Stored_Len,
            Body_At     => Loose (Row).Body_At,
            Body_Len    => Loose (Row).Body_Len,
            Compressed  => (if Loose (Row).Compressed /= 0 then 1 else 0));
      end loop;
      Document.Compute (Document.Counts (0, 0, Loose'Length, Heap.No_Rows), File'Length, Inflated'Length, 0, L, Fits);
      if not Fits then
         Report (Output, Out_Of_Memory, 0);
         return;
      end if;
      Set (Output, Block_Size_Slot, U64 (L.Size));
      Report (Output, Ok, 0);
   end Sections_Build;

   procedure Need (Needed : in out Scratch_Words; Target : Scratch; Value : Offset) with
     Post => Needed (Scratch'Pos (Target)) = U64 (Value)
   is
   begin
      Needed (Scratch'Pos (Target)) := U64 (Value);
   end Need;

   procedure Heap_Sizes (Sizes : in out Scratch_Words) is
   begin
      Need (Sizes, Stack_Scratch, Heap.Frame_Array'Component_Size / Storage_Unit_Bits);
      Need (Sizes, Heap_Scratch, Heap_Rows'Component_Size / Storage_Unit_Bits);
      Need (Sizes, Object_Scratch, Object_Rows'Component_Size / Storage_Unit_Bits);
      Need (Sizes, Bounds_Scratch, Object_Bounds_Rows'Component_Size / Storage_Unit_Bits);
      Need (Sizes, Color_Scratch, Object_Color_Rows'Component_Size / Storage_Unit_Bits);
      Need (Sizes, Detail_Scratch, Object_Detail_Rows'Component_Size / Storage_Unit_Bits);
      Need (Sizes, Ref_Scratch, Ref_Rows'Component_Size / Storage_Unit_Bits);
      Need (Sizes, Text_Run_Scratch, Text_Run_Rows'Component_Size / Storage_Unit_Bits);
      Need (Sizes, Item_Scratch, Item_Rows'Component_Size / Storage_Unit_Bits);
      Need (Sizes, Selector_Range_Scratch, Selector_Range_Rows'Component_Size / Storage_Unit_Bits);
      Need (Sizes, Selector_String_Scratch, Selector_String_Rows'Component_Size / Storage_Unit_Bits);
      Need (Sizes, Plot_Name_Scratch, Plot_Name_Rows'Component_Size / Storage_Unit_Bits);
      Need (Sizes, Plot_Color_Scratch, Plot_Color_Rows'Component_Size / Storage_Unit_Bits);
      Need (Sizes, Constant_Scratch, Bd_Constant_Rows'Component_Size / Storage_Unit_Bits);
      Need (Sizes, Frames_Scratch, Bd_Frames_Rows'Component_Size / Storage_Unit_Bits);
      Need (Sizes, Signal_Scratch, Bd_Signal_Rows'Component_Size / Storage_Unit_Bits);
      Need (Sizes, Primitive_Scratch, Bd_Primitive_Rows'Component_Size / Storage_Unit_Bits);
      Need (Sizes, Foreign_Call_Scratch, Bd_Foreign_Call_Rows'Component_Size / Storage_Unit_Bits);
      Need (Sizes, Numeric_Range_Scratch, Heap.Numeric_Range_Rows'Component_Size / Storage_Unit_Bits);
      Need (Sizes, Graph_Scratch, Fp_Graph_Rows'Component_Size / Storage_Unit_Bits);
      Need (Sizes, Strings_Scratch, 1);
      Need (Sizes, Ref_Source_Scratch, Ref_Rows'Component_Size / Storage_Unit_Bits);
      Need (Sizes, Plot_Name_Source_Scratch, Plot_Name_Rows'Component_Size / Storage_Unit_Bits);
      Need (Sizes, Plot_Color_Source_Scratch, Plot_Color_Rows'Component_Size / Storage_Unit_Bits);
   end Heap_Sizes;

   procedure Need_Rows (Needed : in out Scratch_Words; C : Heap.Tally) with
     Post => Needed (Scratch'Pos (Plot_Color_Source_Scratch)) = U64 (C.Plot_Colors)
   is
   begin
      Need (Needed, Heap_Scratch, C.Heaps);
      Need (Needed, Object_Scratch, C.Objects);
      Need (Needed, Bounds_Scratch, C.Bounds);
      Need (Needed, Color_Scratch, C.Colors);
      Need (Needed, Detail_Scratch, C.Details);
      Need (Needed, Ref_Scratch, C.Refs);
      Need (Needed, Text_Run_Scratch, C.Text_Runs);
      Need (Needed, Item_Scratch, C.Items);
      Need (Needed, Selector_Range_Scratch, C.Selector_Ranges);
      Need (Needed, Selector_String_Scratch, C.Selector_Strings);
      Need (Needed, Plot_Name_Scratch, C.Plot_Names);
      Need (Needed, Plot_Color_Scratch, C.Plot_Colors);
      Need (Needed, Constant_Scratch, C.Constants);
      Need (Needed, Frames_Scratch, C.Frame_Rows);
      Need (Needed, Signal_Scratch, C.Signals);
      Need (Needed, Primitive_Scratch, C.Primitives);
      Need (Needed, Foreign_Call_Scratch, C.Calls);
      Need (Needed, Numeric_Range_Scratch, C.Numerics);
      Need (Needed, Graph_Scratch, C.Graphs);
      Need (Needed, Strings_Scratch, C.Strings);
      Need (Needed, Ref_Source_Scratch, C.Refs);
      Need (Needed, Plot_Name_Source_Scratch, C.Plot_Names);
      Need (Needed, Plot_Color_Source_Scratch, C.Plot_Colors);
   end Need_Rows;

   procedure Heap_Estimate
     (File_Length : U64; Rows : Container.Section_Table; Inflated_Length : U64; Needed : in out Scratch_Words)
   is
      Heap_Bytes : Heap.Total;
      Sections   : Offset;
   begin
      if File_Length > Max_File_Bytes or else Inflated_Length > Max_Inflated_Bytes or else Rows'Length > Heap.Max_Rows
      then
         Need (Needed, Stack_Scratch, 0);
         Need_Rows (Needed, Heap.No_Rows);
         return;
      end if;
      Heap.Measure
        (Rows, Heap.Walk_Budget (Offset (File_Length), Offset (Inflated_Length)), Heap_Bytes, Sections);
      Need (Needed, Stack_Scratch, Offset'Min (Heap.Stack_Bound (Rows), Heap.First_Stack_Depth));
      Need_Rows (Needed, Heap.Estimate (Heap_Bytes, Sections));
   end Heap_Estimate;

   procedure Seal_Rows
     (File             : Bytes;
      H                : Container.Header;
      Has_Container    : Boolean;
      Rows             : Container.Section_Table;
      Inflated         : Bytes;
      Inflated_Length  : Offset;
      Heaps            : Heap.Heap_Table;
      Objects          : Heap.Object_Table;
      Bounds           : Heap.Bounds_Table;
      Colors           : Heap.Color_Table;
      Details          : Heap.Detail_Table;
      Refs             : Heap.Ref_Table;
      Text_Runs        : Heap.Text_Run_Table;
      Items            : Heap.Item_Table;
      Selector_Ranges  : Heap.Selector_Range_Table;
      Selector_Strings : Heap.Selector_String_Table;
      Plot_Names       : Heap.Plot_Name_Table;
      Plot_Colors      : Heap.Plot_Color_Table;
      Constants        : Heap.Constant_Table;
      Frame_Rows       : Heap.Frames_Table;
      Signals          : Heap.Signal_Table;
      Primitives       : Heap.Primitive_Table;
      Calls            : Heap.Foreign_Call_Table;
      Numerics         : Heap.Numeric_Range_Table;
      Graphs           : Heap.Graph_Table;
      Strings          : Bytes;
      Block            : in out Bytes;
      Output           : in out Results)
   with
     Pre =>
       (if Has_Container then Container.Valid_Header (File, H))
       and then
         Consistency.Walked
           (Rows'Length,
            Heaps,
            Objects,
            Bounds'Length,
            Colors'Length,
            Details'Length,
            Refs,
            Items,
            Selector_Strings,
            Plot_Names,
            Plot_Colors,
            Graphs,
            Constants,
            Calls,
            Strings'Length)
   is
      Sealed : Boolean;
   begin
      if not Consistency.Checked
          (Rows,
           Heaps,
           Objects,
           Bounds,
           Details,
           Text_Runs,
           Items,
           Selector_Ranges,
           Selector_Strings,
           Constants,
           Frame_Rows,
           Signals,
           Primitives,
           Calls,
           Numerics,
           Graphs,
           Strings'Length)
      then
         Report (Output, Internal_Fault, Fault'Pos (Inconsistent_Rows));
         return;
      end if;
      Document.Seal
        (File,
         H,
         Has_Container,
         Rows,
         Inflated,
         Inflated_Length,
         Heaps,
         Objects,
         Bounds,
         Colors,
         Details,
         Refs,
         Text_Runs,
         Items,
         Selector_Ranges,
         Selector_Strings,
         Plot_Names,
         Plot_Colors,
         Constants,
         Frame_Rows,
         Signals,
         Primitives,
         Calls,
         Numerics,
         Graphs,
         Strings,
         Block,
         Sealed);
      Set (Output, Done_Slot, (if Sealed then True_Word else False_Word));
   end Seal_Rows;

   procedure Group_Tables
     (Objects           : in out Heap.Object_Table;
      Graphs            : in out Heap.Graph_Table;
      Ref_Source        : Heap.Ref_Table;
      Refs              : in out Heap.Ref_Table;
      Plot_Name_Source  : Heap.Plot_Name_Table;
      Plot_Names        : in out Heap.Plot_Name_Table;
      Plot_Color_Source : Heap.Plot_Color_Table;
      Plot_Colors       : in out Heap.Plot_Color_Table;
      C                 : Heap.Tally)
   with
     Pre  =>
       Objects'Length = C.Objects
       and then Graphs'Length = C.Graphs
       and then Refs'Length = C.Refs
       and then Ref_Source'Length = C.Refs
       and then Plot_Names'Length = C.Plot_Names
       and then Plot_Name_Source'Length = C.Plot_Names
       and then Plot_Colors'Length = C.Plot_Colors
       and then Plot_Color_Source'Length = C.Plot_Colors
       and then Consistency.Rows_Linked (Objects, C.Bounds, C.Colors, C.Details)
       and then Consistency.Refs_Owned (Ref_Source, C.Objects)
       and then Consistency.Plot_Names_Owned (Plot_Name_Source, C.Graphs, C.Strings)
       and then Consistency.Plot_Colors_Owned (Plot_Color_Source, C.Graphs),
     Post =>
       Consistency.Rows_Linked (Objects, C.Bounds, C.Colors, C.Details)
       and then Consistency.Refs_Tiled (Objects, C.Refs)
       and then Consistency.Refs_Grouped (Objects, Refs)
       and then Consistency.Refs_Owned (Refs, C.Objects)
       and then Consistency.Graphs_Tiled (Graphs, C.Plot_Names, C.Plot_Colors)
       and then Consistency.Plot_Names_Grouped (Graphs, Plot_Names, C.Strings)
       and then Consistency.Plot_Colors_Grouped (Graphs, Plot_Colors)
   is
      Walked : constant Heap.Object_Table := Objects with Ghost;
   begin
      Groups.Group_Refs (Objects, Ref_Source, Refs);
      Groups.Links_Kept (Walked, Objects, C.Bounds, C.Colors, C.Details);
      Groups.Group_Plots (Graphs, Plot_Name_Source, Plot_Names, Plot_Color_Source, Plot_Colors, C.Strings);
   end Group_Tables;

   procedure Seal_Tables
     (File             : Bytes;
      H                : Container.Header;
      Has_Container    : Boolean;
      Rows             : Container.Section_Table;
      Inflated         : Bytes;
      Inflated_Length  : Offset;
      Heaps            : Heap.Heap_Table;
      Objects          : Heap.Object_Table;
      Bounds           : Heap.Bounds_Table;
      Colors           : Heap.Color_Table;
      Details          : Heap.Detail_Table;
      Refs             : Heap.Ref_Table;
      Text_Runs        : Heap.Text_Run_Table;
      Items            : Heap.Item_Table;
      Selector_Ranges  : Heap.Selector_Range_Table;
      Selector_Strings : Heap.Selector_String_Table;
      Plot_Names       : Heap.Plot_Name_Table;
      Plot_Colors      : Heap.Plot_Color_Table;
      Constants        : Heap.Constant_Table;
      Frame_Rows       : Heap.Frames_Table;
      Signals          : Heap.Signal_Table;
      Primitives       : Heap.Primitive_Table;
      Calls            : Heap.Foreign_Call_Table;
      Numerics         : Heap.Numeric_Range_Table;
      Graphs           : Heap.Graph_Table;
      Strings          : Bytes;
      C                : Heap.Tally;
      Block            : in out Bytes;
      Output           : in out Results)
   with
     Pre =>
       (if Has_Container then Container.Valid_Header (File, H))
       and then File'Length <= Max_File_Bytes
       and then Rows'Length <= Heap.Max_Rows
       and then Inflated_Length <= Max_Inflated_Bytes
       and then C.Heaps <= Heaps'Length
       and then C.Objects <= Objects'Length
       and then C.Bounds <= Bounds'Length
       and then C.Colors <= Colors'Length
       and then C.Details <= Details'Length
       and then C.Refs <= Refs'Length
       and then C.Text_Runs <= Text_Runs'Length
       and then C.Items <= Items'Length
       and then C.Selector_Ranges <= Selector_Ranges'Length
       and then C.Selector_Strings <= Selector_Strings'Length
       and then C.Plot_Names <= Plot_Names'Length
       and then C.Plot_Colors <= Plot_Colors'Length
       and then C.Constants <= Constants'Length
       and then C.Frame_Rows <= Frame_Rows'Length
       and then C.Signals <= Signals'Length
       and then C.Primitives <= Primitives'Length
       and then C.Calls <= Calls'Length
       and then C.Numerics <= Numerics'Length
       and then C.Graphs <= Graphs'Length
       and then C.Strings <= Strings'Length
       and then
         Consistency.Walked
           (Rows'Length,
            Heaps (0 .. C.Heaps - 1),
            Objects (0 .. C.Objects - 1),
            C.Bounds,
            C.Colors,
            C.Details,
            Refs (0 .. C.Refs - 1),
            Items (0 .. C.Items - 1),
            Selector_Strings (0 .. C.Selector_Strings - 1),
            Plot_Names (0 .. C.Plot_Names - 1),
            Plot_Colors (0 .. C.Plot_Colors - 1),
            Graphs (0 .. C.Graphs - 1),
            Constants (0 .. C.Constants - 1),
            Calls (0 .. C.Calls - 1),
            C.Strings)
   is
      L    : Document.Layout;
      Fits : Boolean;
   begin
      Document.Compute
        (Document.Counts ((if Has_Container then 1 else 0), (if Has_Container then H.Block_Count else 0), Rows'Length, C),
         File'Length,
         Inflated_Length,
         C.Strings,
         L,
         Fits);
      if not Fits then
         Report (Output, Out_Of_Memory, 0);
         return;
      end if;
      Set (Output, Block_Size_Slot, U64 (L.Size));
      if L.Size > Block'Length then
         return;
      end if;
      Seal_Rows
        (File,
         H,
         Has_Container,
         Rows,
         Inflated,
         Inflated_Length,
         Heaps (0 .. C.Heaps - 1),
         Objects (0 .. C.Objects - 1),
         Bounds (0 .. C.Bounds - 1),
         Colors (0 .. C.Colors - 1),
         Details (0 .. C.Details - 1),
         Refs (0 .. C.Refs - 1),
         Text_Runs (0 .. C.Text_Runs - 1),
         Items (0 .. C.Items - 1),
         Selector_Ranges (0 .. C.Selector_Ranges - 1),
         Selector_Strings (0 .. C.Selector_Strings - 1),
         Plot_Names (0 .. C.Plot_Names - 1),
         Plot_Colors (0 .. C.Plot_Colors - 1),
         Constants (0 .. C.Constants - 1),
         Frame_Rows (0 .. C.Frame_Rows - 1),
         Signals (0 .. C.Signals - 1),
         Primitives (0 .. C.Primitives - 1),
         Calls (0 .. C.Calls - 1),
         Numerics (0 .. C.Numerics - 1),
         Graphs (0 .. C.Graphs - 1),
         Strings (0 .. C.Strings - 1),
         Block (0 .. L.Size - 1),
         Output);
   end Seal_Tables;

   procedure Heap_Walk
     (File              : Bytes;
      Rows              : Container.Section_Table;
      Inflated          : Bytes;
      Inflated_Length   : U64;
      Has_Container     : U64;
      Walk_Heaps        : U64;
      Stack             : in out Heap.Frame_Array;
      Heaps             : in out Heap.Heap_Table;
      Objects           : in out Heap.Object_Table;
      Bounds            : in out Heap.Bounds_Table;
      Colors            : in out Heap.Color_Table;
      Details           : in out Heap.Detail_Table;
      Refs              : in out Heap.Ref_Table;
      Text_Runs         : in out Heap.Text_Run_Table;
      Items             : in out Heap.Item_Table;
      Selector_Ranges   : in out Heap.Selector_Range_Table;
      Selector_Strings  : in out Heap.Selector_String_Table;
      Plot_Names        : in out Heap.Plot_Name_Table;
      Plot_Colors       : in out Heap.Plot_Color_Table;
      Constants         : in out Heap.Constant_Table;
      Frame_Rows        : in out Heap.Frames_Table;
      Signals           : in out Heap.Signal_Table;
      Primitives        : in out Heap.Primitive_Table;
      Calls             : in out Heap.Foreign_Call_Table;
      Numerics          : in out Heap.Numeric_Range_Table;
      Graphs            : in out Heap.Graph_Table;
      Strings           : in out Bytes;
      Ref_Source        : in out Heap.Ref_Table;
      Plot_Name_Source  : in out Heap.Plot_Name_Table;
      Plot_Color_Source : in out Heap.Plot_Color_Table;
      Block             : in out Bytes;
      Needed            : in out Scratch_Words;
      Output            : in out Results)
   is
      H        : Container.Header := (others => 0);
      C        : Heap.Tally;
      Overflow : Boolean;
      Result   : Status;
      Detail   : U64;
      Room     : Boolean;
   begin
      Set (Output, Done_Slot, False_Word);
      if Has_Container /= False_Word then
         Container.Read_Header (File, H, Result, Detail);
         if Result /= Ok then
            Report (Output, Result, Detail);
            return;
         end if;
      end if;
      if File'Length > Max_File_Bytes or else Rows'Length > Heap.Max_Rows then
         Report (Output, Too_Large, 0);
         return;
      end if;
      if Inflated_Length > Max_Inflated_Bytes or else Inflated_Length > U64 (Inflated'Length) then
         Report (Output, Internal_Fault, Fault'Pos (Bad_Counts));
         return;
      end if;
      if Walk_Heaps /= False_Word then
         Heap.Walk
           (File,
            Rows,
            Inflated,
            Offset (Inflated_Length),
            Stack,
            Heaps,
            Objects,
            Bounds,
            Colors,
            Details,
            Ref_Source,
            Text_Runs,
            Items,
            Selector_Ranges,
            Selector_Strings,
            Plot_Name_Source,
            Plot_Color_Source,
            Constants,
            Frame_Rows,
            Signals,
            Primitives,
            Calls,
            Numerics,
            Graphs,
            Strings,
            C,
            Overflow);
      else
         C := Heap.No_Rows;
         Overflow := False;
         pragma Assert (Consistency.Rows_Linked (Objects (0 .. C.Objects - 1), C.Bounds, C.Colors, C.Details));
         pragma Assert (Heap.Sources_Owned (Ref_Source, Plot_Name_Source, Plot_Color_Source, C));
         pragma Assert (Consistency.Constants_Placed (Constants (0 .. C.Constants - 1), C.Strings));
         pragma Assert (Consistency.Calls_Placed (Calls (0 .. C.Calls - 1), C.Strings));
      end if;
      Need (Needed, Stack_Scratch, (if Overflow then Heap.Stack_Bound (Rows) else Stack'Length));
      Need_Rows (Needed, C);
      Report (Output, Ok, 0);
      Room :=
        C.Heaps <= Heaps'Length
        and then C.Objects <= Objects'Length
        and then C.Bounds <= Bounds'Length
        and then C.Colors <= Colors'Length
        and then C.Details <= Details'Length
        and then C.Refs <= Refs'Length
        and then C.Refs <= Ref_Source'Length
        and then C.Text_Runs <= Text_Runs'Length
        and then C.Items <= Items'Length
        and then C.Selector_Ranges <= Selector_Ranges'Length
        and then C.Selector_Strings <= Selector_Strings'Length
        and then C.Plot_Names <= Plot_Names'Length
        and then C.Plot_Names <= Plot_Name_Source'Length
        and then C.Plot_Colors <= Plot_Colors'Length
        and then C.Plot_Colors <= Plot_Color_Source'Length
        and then C.Constants <= Constants'Length
        and then C.Frame_Rows <= Frame_Rows'Length
        and then C.Signals <= Signals'Length
        and then C.Primitives <= Primitives'Length
        and then C.Calls <= Calls'Length
        and then C.Numerics <= Numerics'Length
        and then C.Graphs <= Graphs'Length
        and then C.Strings <= Strings'Length;
      if Overflow or else not Room then
         return;
      end if;
      pragma Assert (Consistency.Rows_Linked (Objects (0 .. C.Objects - 1), C.Bounds, C.Colors, C.Details));
      Heap.Sources_Are_Owned (Ref_Source, Plot_Name_Source, Plot_Color_Source, C);
      Group_Tables
        (Objects (0 .. C.Objects - 1),
         Graphs (0 .. C.Graphs - 1),
         Ref_Source (0 .. C.Refs - 1),
         Refs (0 .. C.Refs - 1),
         Plot_Name_Source (0 .. C.Plot_Names - 1),
         Plot_Names (0 .. C.Plot_Names - 1),
         Plot_Color_Source (0 .. C.Plot_Colors - 1),
         Plot_Colors (0 .. C.Plot_Colors - 1),
         C);
      Seal_Tables
        (File,
         H,
         Has_Container /= False_Word,
         Rows,
         Inflated,
         Offset (Inflated_Length),
         Heaps,
         Objects,
         Bounds,
         Colors,
         Details,
         Refs,
         Text_Runs,
         Items,
         Selector_Ranges,
         Selector_Strings,
         Plot_Names,
         Plot_Colors,
         Constants,
         Frame_Rows,
         Signals,
         Primitives,
         Calls,
         Numerics,
         Graphs,
         Strings,
         C,
         Block,
         Output);
   end Heap_Walk;

   function Counted (Words : Scratch_Words) return Boolean is
     (for all Word of Words => Word <= Heap.Max_Walked);

   function Count_Of (Words : Scratch_Words; Which : Scratch) return Heap.Total is
     (Offset (Words (Scratch'Pos (Which))))
   with Pre => Counted (Words);

   procedure Block_Capacity
     (File            : Bytes;
      Rows            : Container.Section_Table;
      Inflated_Length : U64;
      Has_Container   : U64;
      Capacities      : Scratch_Words;
      Output          : in out Results)
   is
      H      : Container.Header := (others => 0);
      Result : Status;
      Detail : U64;
      L      : Document.Layout;
      Fits   : Boolean;
   begin
      if Has_Container /= False_Word then
         Container.Read_Header (File, H, Result, Detail);
         if Result /= Ok then
            Report (Output, Result, Detail);
            return;
         end if;
      end if;
      if Inflated_Length > Max_Inflated_Bytes or else not Counted (Capacities) then
         Report (Output, Internal_Fault, Fault'Pos (Bad_Counts));
         return;
      end if;
      Document.Compute
        (Document.Counts
           ((if Has_Container /= False_Word then 1 else 0),
            (if Has_Container /= False_Word then H.Block_Count else 0),
            Rows'Length,
            (Heaps            => Count_Of (Capacities, Heap_Scratch),
             Objects          => Count_Of (Capacities, Object_Scratch),
             Bounds           => Count_Of (Capacities, Bounds_Scratch),
             Colors           => Count_Of (Capacities, Color_Scratch),
             Details          => Count_Of (Capacities, Detail_Scratch),
             Refs             => Count_Of (Capacities, Ref_Scratch),
             Text_Runs        => Count_Of (Capacities, Text_Run_Scratch),
             Items            => Count_Of (Capacities, Item_Scratch),
             Selector_Ranges  => Count_Of (Capacities, Selector_Range_Scratch),
             Selector_Strings => Count_Of (Capacities, Selector_String_Scratch),
             Plot_Names       => Count_Of (Capacities, Plot_Name_Scratch),
             Plot_Colors      => Count_Of (Capacities, Plot_Color_Scratch),
             Constants        => Count_Of (Capacities, Constant_Scratch),
             Frame_Rows       => Count_Of (Capacities, Frames_Scratch),
             Signals          => Count_Of (Capacities, Signal_Scratch),
             Primitives       => Count_Of (Capacities, Primitive_Scratch),
             Calls            => Count_Of (Capacities, Foreign_Call_Scratch),
             Numerics         => Count_Of (Capacities, Numeric_Range_Scratch),
             Graphs           => Count_Of (Capacities, Graph_Scratch),
             Strings          => Count_Of (Capacities, Strings_Scratch))),
         File'Length,
         Offset (Inflated_Length),
         Count_Of (Capacities, Strings_Scratch),
         L,
         Fits);
      if not Fits then
         Report (Output, Out_Of_Memory, 0);
         return;
      end if;
      Set (Output, Block_Size_Slot, U64 (L.Size));
      Report (Output, Ok, 0);
   end Block_Capacity;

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
      Set (Output, Sections_Slot, U64 (V.Sections));
      Set (Output, Segment_Capacity_Slot, U64 (Emit.Segment_Capacity (V.Sections)));
      Report (Output, Ok, 0);
   end Emit_Open;

   procedure Emit_Measure
     (File : Bytes; Edits : Emit.Edit_Table; Sections : U64; Payloads_Length : U64; Output : in out Results)
   is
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
      if Sections > U32_Last or else Payloads_Length > Max_Offset then
         Report (Output, Too_Large, 0);
         return;
      end if;
      Emit.Deflate_Capacity (Edits, Capacity, Result);
      Set (Output, Descriptor_Count_Slot, U64 (L.Descriptor_Count));
      Set (Output, Deflate_Capacity_Slot, U64 (Capacity));
      Set
        (Output,
         Block_Capacity_Slot,
         U64 (Emit.Block_Capacity (File'Length, Offset (Sections), Offset (Payloads_Length), Capacity)));
      Report (Output, Result, 0);
   end Emit_Measure;

   procedure Emit_Write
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
      Block       : in out Bytes;
      Output      : in out Results)
   is
      L      : Container.Info_Layout;
      Size   : Offset;
      Filled : Boolean;
      Result : Status;
      Detail : U64;
   begin
      Container.Read_Info_Layout (File, L, Result, Detail);
      if Result /= Ok then
         Set (Output, Done_Slot, False_Word);
         Report (Output, Result, Detail);
         return;
      end if;
      Emit.Write
        (File,
         L,
         Sec_Rels,
         Edits,
         Payloads,
         (Flags and Emit_Flag_Realign) /= 0,
         Sorted,
         Order,
         Edit_Plans,
         Descriptors,
         Deflated,
         Pieces,
         Block,
         Size,
         Filled,
         Result,
         Detail);
      Set (Output, Block_Size_Slot, U64 (Size));
      Set (Output, Done_Slot, (if Filled then True_Word else False_Word));
      Report (Output, Result, Detail);
   end Emit_Write;

end Lw.Api;
