with Lw.Heap_Records;
with Lw.Heap_Section;
with Lw.Records;

package body Lw.Heap is

   use Lw.Consistency;
   use Lw.Records;
   use Lw.Tables;

   Bd_Tag : constant U32 :=
     Character'Pos ('B') * 2 ** 24 + Character'Pos ('D') * 2 ** 16 + Character'Pos ('H') * 2 ** 8 + Character'Pos ('b');
   Fp_Tag : constant U32 :=
     Character'Pos ('F') * 2 ** 24 + Character'Pos ('P') * 2 ** 16 + Character'Pos ('H') * 2 ** 8 + Character'Pos ('b');

   function Tag_Word (Kind : Heap_Kind) return U32 is
     (case Kind is
        when Block_Diagram => Bd_Tag,
        when Front_Panel => Fp_Tag);


   procedure Measure (Rows : Container.Section_Table; Budget : Total; Heap_Bytes : out Total; Sections : out Offset)
   is
   begin
      Heap_Bytes := 0;
      Sections := 0;
      for Row in Rows'Range loop
         pragma Loop_Invariant (Heap_Bytes <= Budget and then Sections <= Row);
         if Rows (Row).Tag in Bd_Tag | Fp_Tag and then Rows (Row).Body_Len >= Min_Body_Length then
            Heap_Bytes := Heap_Bytes + Offset'Min (Offset (Rows (Row).Body_Len), Budget - Heap_Bytes);
            Sections := Sections + 1;
         end if;
      end loop;
   end Measure;

   function Heaps_So_Far (Heaps : Heap_Table; Count : Offset; Objects : Offset; Sections : Offset) return Boolean is
     (if Count <= Heaps'Length
      then
        (for all R in 0 .. Count - 1 =>
           Offset (Heaps (R).Section) < Sections
           and then Heaps (R).Kind <= Heap_Kind'Pos (Heap_Kind'Last)
           and then Heap_First (Heaps, R) = (if R = 0 then 0 else Heap_End (Heaps, R - 1)))
        and then (if Count = 0 then Objects = 0 else Heap_End (Heaps, Count - 1) = Objects));

   procedure Add_Heap
     (Heaps    : in out Heap_Table;
      Count    : in out Offset;
      Section  : Offset;
      Kind     : Heap_Kind;
      First    : Offset;
      Objects  : Offset;
      Sections : Offset)
   with
     Pre  =>
       Count <= Max_Walked
       and then Section < Sections
       and then Sections <= Max_Rows
       and then First <= Objects
       and then Objects <= Max_Walked
       and then Heaps_So_Far (Heaps, Count, First, Sections),
     Post => Count = Count'Old + 1 and then Heaps_So_Far (Heaps, Count, Objects, Sections)
   is
      Before : constant Heap_Table := Heaps with Ghost;
   begin
      if Count < Heaps'Length then
         Heaps (Count) :=
           (Section       => U32 (Section),
            Objects_First => U32 (First),
            Objects_Count => U32 (Objects - First),
            Kind          => Heap_Kind'Pos (Kind));
         pragma Assert (for all R in 0 .. Count - 1 => Heaps (R) = Before (R));
         pragma Assert (Heap_First (Heaps, Count) = First);
         pragma Assert (Heap_End (Heaps, Count) = Objects);
         pragma Assert (if Count > 0 then Heap_End (Heaps, Count - 1) = First);
         pragma Assert
           (for all R in 0 .. Count - 1 =>
              Heap_First (Heaps, R) = (if R = 0 then 0 else Heap_End (Heaps, R - 1)));
      end if;
      Count := Count + 1;
   end Add_Heap;

   procedure Heaps_Are_Tiled (Heaps : Heap_Table; Count : Offset; Objects : Offset; Sections : Offset) with
     Ghost,
     Pre  => Count <= Heaps'Length and then Heaps_So_Far (Heaps, Count, Objects, Sections),
     Post => Heaps_Tiled (Heaps (0 .. Count - 1), Objects, Sections)
   is
      Part : constant Heap_Table := Heaps (0 .. Count - 1);
   begin
      pragma Assert (for all R in 0 .. Count - 1 => Part (R) = Heaps (R));
      pragma Assert (for all R in 0 .. Count - 1 => Heap_First (Part, R) = Heap_First (Heaps, R));
      pragma Assert (for all R in 0 .. Count - 1 => Heap_End (Part, R) = Heap_End (Heaps, R));
      pragma Assert
        (for all R in Part'Range => Heap_First (Part, R) = (if R = 0 then 0 else Heap_End (Part, R - 1)));
      pragma Assert (Heaps_Tiled (Part, Objects, Sections));
   end Heaps_Are_Tiled;

   function Longest_Heap (Rows : Container.Section_Table) return Offset with
     Post =>
       Longest_Heap'Result <= U32_Last
       and then
         (for all Row in Rows'Range =>
            (if Rows (Row).Tag in Bd_Tag | Fp_Tag then Offset (Rows (Row).Body_Len) <= Longest_Heap'Result))
   is
      Longest : Offset := 0;
   begin
      for Row in Rows'Range loop
         pragma Loop_Invariant (Longest <= U32_Last);
         pragma Loop_Invariant
           (for all R in 0 .. Row - 1 =>
              (if Rows (R).Tag in Bd_Tag | Fp_Tag then Offset (Rows (R).Body_Len) <= Longest));
         if Rows (Row).Tag in Bd_Tag | Fp_Tag then
            Longest := Offset'Max (Longest, Offset (Rows (Row).Body_Len));
         end if;
      end loop;
      return Longest;
   end Longest_Heap;

   function Stack_Bound (Rows : Container.Section_Table) return Offset is
     (Longest_Heap (Rows) / Min_Object_Bytes + 1);

   procedure Walk_Section
     (File             : Bytes;
      Inflated         : Bytes;
      Inflated_Length  : Offset;
      Row              : Section_Row;
      Kind             : Heap_Kind;
      Walked           : Offset;
      Stack            : in out Frame_Array;
      Objects          : in out Object_Table;
      Bounds           : in out Bounds_Table;
      Colors           : in out Color_Table;
      Details          : in out Detail_Table;
      Refs             : in out Ref_Table;
      Text_Runs        : in out Text_Run_Table;
      Items            : in out Item_Table;
      Selector_Ranges  : in out Selector_Range_Table;
      Selector_Strings : in out Selector_String_Table;
      Plot_Names       : in out Plot_Name_Table;
      Plot_Colors      : in out Plot_Color_Table;
      Constants        : in out Constant_Table;
      Frame_Rows       : in out Frames_Table;
      Signals          : in out Signal_Table;
      Primitives       : in out Primitive_Table;
      Calls            : in out Foreign_Call_Table;
      Numerics         : in out Numeric_Range_Table;
      Graphs           : in out Graph_Table;
      Strings          : in out Bytes;
      C                : in out Tally;
      Stack_Overflow   : in out Boolean;
      Found            : out Boolean)
   with
     Relaxed_Initialization => Stack,
     Pre  =>
       Stack'First = 0
       and then Inflated_Length <= Inflated'Length
       and then Offset (Row.Body_Len) >= Min_Body_Length
       and then Walked <= Max_Walked
       and then Offset (Row.Body_Len) <= Max_Walked - Walked
       and then Within (C, Walked)
       and then Heap_Section.Placed (Refs, Items, Selector_Strings, Plot_Names, Plot_Colors, C)
       and then Heap_Records.Objects_Within (Objects, C.Objects, Heap_Records.Links (C))
       and then Heap_Records.Constants_Within (Constants, C.Constants, C.Strings)
       and then Heap_Records.Calls_Within (Calls, C.Calls, C.Strings),
     Post =>
       Within (C, Walked + Offset (Row.Body_Len))
       and then C.Objects >= C.Objects'Old
       and then Heap_Section.Placed (Refs, Items, Selector_Strings, Plot_Names, Plot_Colors, C)
       and then Heap_Records.Objects_Within (Objects, C.Objects, Heap_Records.Links (C))
       and then Heap_Records.Constants_Within (Constants, C.Constants, C.Strings)
       and then Heap_Records.Calls_Within (Calls, C.Calls, C.Strings)
       and then (if Stack'Length > Offset (Row.Body_Len) / Min_Object_Bytes then Stack_Overflow = Stack_Overflow'Old)
       and then (if not Found then C = C'Old and then Stack_Overflow = Stack_Overflow'Old)
   is
      Lo     : constant Offset := Offset (Row.Body_At);
      Length : constant Offset := Offset (Row.Body_Len);
   begin
      Found := False;
      if Row.Compressed /= 0 then
         if Lo <= Inflated_Length and then Length <= Inflated_Length - Lo then
            Found := True;
            Heap_Section.Walk
              (Inflated,
               Lo,
               Lo + Length,
               Kind,
               Walked,
               Stack,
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
               Stack_Overflow);
         end if;
      elsif Lo <= File'Length and then Length <= File'Length - Lo then
         Found := True;
         Heap_Section.Walk
           (File,
            Lo,
            Lo + Length,
            Kind,
            Walked,
            Stack,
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
            Stack_Overflow);
      end if;
   end Walk_Section;

   procedure Refs_Are_Owned (Refs : Ref_Table; Count : Offset; Objects : Offset) with
     Ghost,
     Pre  => Count <= Refs'Length and then Heap_Records.Refs_Within (Refs, Count, Objects),
     Post => Refs_Owned (Refs (0 .. Count - 1), Objects)
   is
      Part : constant Ref_Table := Refs (0 .. Count - 1);
   begin
      pragma Assert (for all R in 0 .. Count - 1 => Part (R) = Refs (R));
      pragma Assert (Refs_Owned (Part, Objects));
   end Refs_Are_Owned;

   procedure Names_Are_Owned (Rows : Plot_Name_Table; Count : Offset; Graphs : Offset; Used : Offset) with
     Ghost,
     Pre  => Count <= Rows'Length and then Heap_Records.Names_Within (Rows, Count, Graphs, Used),
     Post => Plot_Names_Owned (Rows (0 .. Count - 1), Graphs, Used)
   is
      Part : constant Plot_Name_Table := Rows (0 .. Count - 1);
   begin
      pragma Assert (for all R in 0 .. Count - 1 => Part (R) = Rows (R));
      pragma Assert (Plot_Names_Owned (Part, Graphs, Used));
   end Names_Are_Owned;

   procedure Colors_Are_Owned (Rows : Plot_Color_Table; Count : Offset; Graphs : Offset) with
     Ghost,
     Pre  => Count <= Rows'Length and then Heap_Records.Colors_Within (Rows, Count, Graphs),
     Post => Plot_Colors_Owned (Rows (0 .. Count - 1), Graphs)
   is
      Part : constant Plot_Color_Table := Rows (0 .. Count - 1);
   begin
      pragma Assert (for all R in 0 .. Count - 1 => Part (R) = Rows (R));
      pragma Assert (Plot_Colors_Owned (Part, Graphs));
   end Colors_Are_Owned;

   function Sources_Owned
     (Refs : Ref_Table; Plot_Names : Plot_Name_Table; Plot_Colors : Plot_Color_Table; C : Tally) return Boolean
   is ((for all R in 0 .. Offset'Min (C.Refs, Refs'Length) - 1 => Offset (Refs (R).Owner) < C.Objects)
       and then
         (for all R in 0 .. Offset'Min (C.Plot_Names, Plot_Names'Length) - 1 =>
            Offset (Plot_Names (R).Owner) < C.Graphs
            and then Span_Within (Plot_Names (R).Text_At, Plot_Names (R).Text_Len, C.Strings))
       and then
         (for all R in 0 .. Offset'Min (C.Plot_Colors, Plot_Colors'Length) - 1 =>
            Offset (Plot_Colors (R).Owner) < C.Graphs));

   procedure Sources_Are_Owned
     (Refs : Ref_Table; Plot_Names : Plot_Name_Table; Plot_Colors : Plot_Color_Table; C : Tally) is
   begin
      Refs_Are_Owned (Refs, C.Refs, C.Objects);
      Names_Are_Owned (Plot_Names, C.Plot_Names, C.Graphs, C.Strings);
      Colors_Are_Owned (Plot_Colors, C.Plot_Colors, C.Graphs);
   end Sources_Are_Owned;

   procedure Objects_Are_Linked (Objects : Object_Table; Count : Offset; L : Heap_Records.Link_Counts) with
     Ghost,
     Pre  => Count <= Objects'Length and then Heap_Records.Objects_Within (Objects, Count, L),
     Post => Rows_Linked (Objects (0 .. Count - 1), L.Bounds, L.Colors, L.Details)
   is
      Part : constant Object_Table := Objects (0 .. Count - 1);
   begin
      pragma Assert (for all R in 0 .. Count - 1 => Part (R) = Objects (R));
      pragma Assert (for all R in 0 .. Count - 1 => Heap_Records.Row_Linked (Part (R), R, L));
      pragma Assert (Rows_Linked (Part, L.Bounds, L.Colors, L.Details));
   end Objects_Are_Linked;

   procedure Constants_Are_Placed (Rows : Constant_Table; Count : Offset; Used : Offset) with
     Ghost,
     Pre  => Count <= Rows'Length and then Heap_Records.Constants_Within (Rows, Count, Used),
     Post => Constants_Placed (Rows (0 .. Count - 1), Used)
   is
      Part : constant Constant_Table := Rows (0 .. Count - 1);
   begin
      pragma Assert (for all R in 0 .. Count - 1 => Part (R) = Rows (R));
      pragma Assert (Constants_Placed (Part, Used));
   end Constants_Are_Placed;

   procedure Calls_Are_Placed (Rows : Foreign_Call_Table; Count : Offset; Used : Offset) with
     Ghost,
     Pre  => Count <= Rows'Length and then Heap_Records.Calls_Within (Rows, Count, Used),
     Post => Calls_Placed (Rows (0 .. Count - 1), Used)
   is
      Part : constant Foreign_Call_Table := Rows (0 .. Count - 1);
   begin
      pragma Assert (for all R in 0 .. Count - 1 => Part (R) = Rows (R));
      pragma Assert (Calls_Placed (Part, Used));
   end Calls_Are_Placed;

   procedure Set_Heaps (C : in out Tally; Count : Offset; Walked : Offset; Larger : Offset) with
     Pre  =>
       Within (C, Walked)
       and then Count <= Max_Walked
       and then Min_Record_Bytes * Count <= Walked
       and then Walked <= Larger
       and then Larger <= Max_Walked,
     Post => Within (C, Larger) and then C = (C'Old with delta Heaps => Count)
   is
   begin
      C.Heaps := Count;
   end Set_Heaps;

   procedure Walk_Heaps
     (File             : Bytes;
      Rows             : Container.Section_Table;
      Inflated         : Bytes;
      Inflated_Length  : Offset;
      Stack            : in out Frame_Array;
      Heaps            : in out Heap_Table;
      Objects          : in out Object_Table;
      Bounds           : in out Bounds_Table;
      Colors           : in out Color_Table;
      Details          : in out Detail_Table;
      Refs             : in out Ref_Table;
      Text_Runs        : in out Text_Run_Table;
      Items            : in out Item_Table;
      Selector_Ranges  : in out Selector_Range_Table;
      Selector_Strings : in out Selector_String_Table;
      Plot_Names       : in out Plot_Name_Table;
      Plot_Colors      : in out Plot_Color_Table;
      Constants        : in out Constant_Table;
      Frame_Rows       : in out Frames_Table;
      Signals          : in out Signal_Table;
      Primitives       : in out Primitive_Table;
      Calls            : in out Foreign_Call_Table;
      Numerics         : in out Numeric_Range_Table;
      Graphs           : in out Graph_Table;
      Strings          : in out Bytes;
      C                : out Tally;
      Stack_Overflow   : out Boolean)
   with
     Relaxed_Initialization => Stack,
     Pre  =>
       Stack'First = 0
       and then File'Length <= Max_File_Bytes
       and then Rows'Length <= Max_Rows
       and then Inflated_Length <= Max_Inflated_Bytes
       and then Inflated_Length <= Inflated'Length,
     Post =>
       Within (C, Walk_Budget (File'Length, Inflated_Length))
       and then (if Stack'Length >= Stack_Bound (Rows) then not Stack_Overflow)
       and then Heap_Section.Placed (Refs, Items, Selector_Strings, Plot_Names, Plot_Colors, C)
       and then Heap_Records.Objects_Within (Objects, C.Objects, Heap_Records.Links (C))
       and then Heap_Records.Constants_Within (Constants, C.Constants, C.Strings)
       and then Heap_Records.Calls_Within (Calls, C.Calls, C.Strings)
       and then (if not Stack_Overflow then Heaps_So_Far (Heaps, C.Heaps, C.Objects, Rows'Length))
   is
      Total  : constant Offset := Walk_Budget (File'Length, Inflated_Length);
      Budget : Offset := Total;
      Walked : Offset := 0;
      Count  : Offset := 0;
      Length : Offset;
      First  : Offset;
      Found  : Boolean;
   begin
      C := No_Rows;
      Stack_Overflow := False;
      for Kind in Heap_Kind loop
         pragma Loop_Invariant (Within (C, Walked) and then Walked + Budget = Total and then not Stack_Overflow);
         pragma Loop_Invariant (Min_Record_Bytes * Count <= Walked);
         pragma Loop_Invariant (Heaps_So_Far (Heaps, Count, C.Objects, Rows'Length));
         pragma Loop_Invariant (Heap_Section.Placed (Refs, Items, Selector_Strings, Plot_Names, Plot_Colors, C));
         pragma Loop_Invariant (Heap_Records.Objects_Within (Objects, C.Objects, Heap_Records.Links (C)));
         pragma Loop_Invariant (Heap_Records.Constants_Within (Constants, C.Constants, C.Strings));
         pragma Loop_Invariant (Heap_Records.Calls_Within (Calls, C.Calls, C.Strings));
         for Row in Rows'Range loop
            pragma Loop_Invariant (Within (C, Walked) and then Walked + Budget = Total and then not Stack_Overflow);
            pragma Loop_Invariant (Min_Record_Bytes * Count <= Walked);
            pragma Loop_Invariant (Heaps_So_Far (Heaps, Count, C.Objects, Rows'Length));
            pragma Loop_Invariant (Heap_Section.Placed (Refs, Items, Selector_Strings, Plot_Names, Plot_Colors, C));
            pragma Loop_Invariant (Heap_Records.Objects_Within (Objects, C.Objects, Heap_Records.Links (C)));
            pragma Loop_Invariant (Heap_Records.Constants_Within (Constants, C.Constants, C.Strings));
            pragma Loop_Invariant (Heap_Records.Calls_Within (Calls, C.Calls, C.Strings));
            Length := Offset (Rows (Row).Body_Len);
            if Rows (Row).Tag = Tag_Word (Kind) and then Length >= Min_Body_Length and then Length <= Budget then
               pragma Assert (Length <= Longest_Heap (Rows));
               pragma Assert (if Stack'Length >= Stack_Bound (Rows) then Stack'Length > Length / Min_Object_Bytes);
               Budget := Budget - Length;
               First := C.Objects;
               Walk_Section
                 (File,
                  Inflated,
                  Inflated_Length,
                  Rows (Row),
                  Kind,
                  Walked,
                  Stack,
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
                  Stack_Overflow,
                  Found);
               Walked := Walked + Length;
               if Stack_Overflow then
                  Set_Heaps (C, Count, Walked, Total);
                  return;
               end if;
               if Found then
                  Add_Heap (Heaps, Count, Row, Kind, First, C.Objects, Rows'Length);
               end if;
            end if;
         end loop;
      end loop;
      Set_Heaps (C, Count, Walked, Total);
   end Walk_Heaps;

   procedure Items_Are_Placed (Rows : Item_Table; Count : Offset; Used : Offset) with
     Ghost,
     Pre  => Count <= Rows'Length and then Heap_Records.Items_Within (Rows, Count, Used),
     Post => Items_Placed (Rows (0 .. Count - 1), Used)
   is
      Part : constant Item_Table := Rows (0 .. Count - 1);
   begin
      pragma Assert (for all R in 0 .. Count - 1 => Part (R) = Rows (R));
      pragma Assert (Items_Placed (Part, Used));
   end Items_Are_Placed;

   procedure Pool_Is_Placed (Rows : Selector_String_Table; Count : Offset; Used : Offset) with
     Ghost,
     Pre  => Count <= Rows'Length and then Heap_Records.Pool_Within (Rows, Count, Used),
     Post => Selector_Strings_Placed (Rows (0 .. Count - 1), Used)
   is
      Part : constant Selector_String_Table := Rows (0 .. Count - 1);
   begin
      pragma Assert (for all R in 0 .. Count - 1 => Part (R) = Rows (R));
      pragma Assert (Selector_Strings_Placed (Part, Used));
   end Pool_Is_Placed;

   procedure Conclude
     (Sections         : Offset;
      Heaps            : Heap_Table;
      Objects          : Object_Table;
      Refs             : Ref_Table;
      Items            : Item_Table;
      Selector_Strings : Selector_String_Table;
      Plot_Names       : Plot_Name_Table;
      Plot_Colors      : Plot_Color_Table;
      Constants        : Constant_Table;
      Calls            : Foreign_Call_Table;
      C                : Tally;
      Stack_Overflow   : Boolean)
   with
     Ghost,
     Pre  =>
       Heap_Section.Placed (Refs, Items, Selector_Strings, Plot_Names, Plot_Colors, C)
       and then Heap_Records.Objects_Within (Objects, C.Objects, Heap_Records.Links (C))
       and then Heap_Records.Constants_Within (Constants, C.Constants, C.Strings)
       and then Heap_Records.Calls_Within (Calls, C.Calls, C.Strings)
       and then (if not Stack_Overflow then Heaps_So_Far (Heaps, C.Heaps, C.Objects, Sections)),
     Post =>
       (if not Stack_Overflow and then C.Heaps <= Heaps'Length
        then Heaps_Tiled (Heaps (0 .. C.Heaps - 1), C.Objects, Sections))
       and then (if C.Items <= Items'Length then Items_Placed (Items (0 .. C.Items - 1), C.Strings))
       and then
         (if C.Selector_Strings <= Selector_Strings'Length
          then Selector_Strings_Placed (Selector_Strings (0 .. C.Selector_Strings - 1), C.Strings))
       and then
         (if C.Objects <= Objects'Length
          then Rows_Linked (Objects (0 .. C.Objects - 1), C.Bounds, C.Colors, C.Details))
       and then
         (if C.Constants <= Constants'Length then Constants_Placed (Constants (0 .. C.Constants - 1), C.Strings))
       and then (if C.Calls <= Calls'Length then Calls_Placed (Calls (0 .. C.Calls - 1), C.Strings))
       and then Heap_Records.Refs_Within (Refs, C.Refs, C.Objects)
       and then Heap_Records.Names_Within (Plot_Names, C.Plot_Names, C.Graphs, C.Strings)
       and then Heap_Records.Colors_Within (Plot_Colors, C.Plot_Colors, C.Graphs)
   is
   begin
      if not Stack_Overflow and then C.Heaps <= Heaps'Length then
         Heaps_Are_Tiled (Heaps, C.Heaps, C.Objects, Sections);
      end if;
      if C.Items <= Items'Length then
         Items_Are_Placed (Items, C.Items, C.Strings);
      end if;
      if C.Selector_Strings <= Selector_Strings'Length then
         Pool_Is_Placed (Selector_Strings, C.Selector_Strings, C.Strings);
      end if;
      if C.Objects <= Objects'Length then
         Objects_Are_Linked (Objects, C.Objects, Heap_Records.Links (C));
      end if;
      if C.Constants <= Constants'Length then
         Constants_Are_Placed (Constants, C.Constants, C.Strings);
      end if;
      if C.Calls <= Calls'Length then
         Calls_Are_Placed (Calls, C.Calls, C.Strings);
      end if;
   end Conclude;

   procedure Walk
     (File             : Bytes;
      Rows             : Container.Section_Table;
      Inflated         : Bytes;
      Inflated_Length  : Offset;
      Stack            : in out Frame_Array;
      Heaps            : in out Heap_Table;
      Objects          : in out Object_Table;
      Bounds           : in out Bounds_Table;
      Colors           : in out Color_Table;
      Details          : in out Detail_Table;
      Refs             : in out Ref_Table;
      Text_Runs        : in out Text_Run_Table;
      Items            : in out Item_Table;
      Selector_Ranges  : in out Selector_Range_Table;
      Selector_Strings : in out Selector_String_Table;
      Plot_Names       : in out Plot_Name_Table;
      Plot_Colors      : in out Plot_Color_Table;
      Constants        : in out Constant_Table;
      Frame_Rows       : in out Frames_Table;
      Signals          : in out Signal_Table;
      Primitives       : in out Primitive_Table;
      Calls            : in out Foreign_Call_Table;
      Numerics         : in out Numeric_Range_Table;
      Graphs           : in out Graph_Table;
      Strings          : in out Bytes;
      C                : out Tally;
      Stack_Overflow   : out Boolean)
   is
   begin
      Walk_Heaps
        (File,
         Rows,
         Inflated,
         Inflated_Length,
         Stack,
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
         Stack_Overflow);
      Conclude
        (Rows'Length,
         Heaps,
         Objects,
         Refs,
         Items,
         Selector_Strings,
         Plot_Names,
         Plot_Colors,
         Constants,
         Calls,
         C,
         Stack_Overflow);
   end Walk;

end Lw.Heap;
