with Lw.Container;
with Lw.Heap_Rows;
with Lw.Records;
with Lw.Tables;

package Lw.Consistency with
  Pure,
  Always_Terminates
is

   use Lw.Heap_Rows;
   use type Lw.Tables.Heap_Kind;

   function Span_Within (At_Field : U32; Length : U32; Limit : Offset) return Boolean is
     (Offset (At_Field) <= Limit and then Offset (Length) <= Limit - Offset (At_Field));

   function Optional_Row (Index : I32; Limit : Offset) return Boolean is (Index >= None and then I64 (Index) < Limit);

   function Row_Within (Index : I32; Limit : Offset) return Boolean is (Index >= 0 and then I64 (Index) < Limit);

   function Refs_First (Objects : Object_Table; Row : Offset) return Offset is
     (if Row = 0 then 0 else Offset (Objects (Row - 1).Refs_End))
   with Pre => Row in Objects'Range;

   function Refs_End (Objects : Object_Table; Row : Offset) return Offset is (Offset (Objects (Row).Refs_End)) with
     Pre => Row in Objects'Range;

   function Rows_Linked (Objects : Object_Table; Bounds : Offset; Colors : Offset; Details : Offset) return Boolean
   is (for all Row in Objects'Range =>
         Objects (Row).Parent >= None
         and then I64 (Objects (Row).Parent) < Row
         and then Optional_Row (Objects (Row).Bounds, Bounds)
         and then Optional_Row (Objects (Row).Color, Colors)
         and then Optional_Row (Objects (Row).Detail, Details));

   function Refs_Tiled (Objects : Object_Table; Refs : Offset) return Boolean is
     ((for all Row in Objects'Range =>
         Refs_First (Objects, Row) <= Refs_End (Objects, Row) and then Refs_End (Objects, Row) <= Refs)
      and then (if Objects'Length = 0 then Refs = 0 else Refs_End (Objects, Objects'Last) = Refs));

   function Objects_Linked
     (Objects : Object_Table; Bounds : Offset; Colors : Offset; Details : Offset; Refs : Offset) return Boolean
   is (Rows_Linked (Objects, Bounds, Colors, Details) and then Refs_Tiled (Objects, Refs));

   function Refs_Grouped (Objects : Object_Table; Refs : Ref_Table) return Boolean is
     (for all Row in Objects'Range =>
        (for all Ref in Refs_First (Objects, Row) .. Refs_End (Objects, Row) - 1 =>
           Ref in Refs'Range and then Offset (Refs (Ref).Owner) = Row));

   function Heap_First (Heaps : Heap_Table; Row : Offset) return Offset is (Offset (Heaps (Row).Objects_First)) with
     Pre => Row in Heaps'Range;

   function Heap_End (Heaps : Heap_Table; Row : Offset) return Offset is
     (Offset (Heaps (Row).Objects_First) + Offset (Heaps (Row).Objects_Count))
   with Pre => Row in Heaps'Range;

   function Heaps_Tiled (Heaps : Heap_Table; Objects : Offset; Sections : Offset) return Boolean is
     ((for all Row in Heaps'Range =>
          Offset (Heaps (Row).Section) < Sections
          and then Heaps (Row).Kind <= Tables.Heap_Kind'Pos (Tables.Heap_Kind'Last)
          and then Heap_First (Heaps, Row) = (if Row = 0 then 0 else Heap_End (Heaps, Row - 1)))
       and then (if Heaps'Length = 0 then Objects = 0 else Heap_End (Heaps, Heaps'Last) = Objects));

   function Object_Placed
     (Object     : Tables.Object_Row;
      Bd         : Boolean;
      Length     : Offset;
      Bounds     : Bounds_Table;
      Details    : Detail_Table;
      Constants  : Constant_Table;
      Frame_Rows : Offset;
      Signals    : Signal_Table;
      Primitives : Offset;
      Calls      : Offset;
      Numerics   : Offset;
      Graphs     : Offset) return Boolean
   is (Object.Offset <= Object.End_Field
       and then Offset (Object.End_Field) <= Length
       and then
         (if Row_Within (Object.Bounds, Bounds'Length)
          then Span_Within (Bounds (Offset (Object.Bounds)).Offset, Records.Rect_Payload_Length, Length))
       and then
         (if Row_Within (Object.Detail, Details'Length)
          then
            Span_Within
              (Details (Offset (Object.Detail)).Label_Offset, Details (Offset (Object.Detail)).Label_Length, Length))
       and then
         (case Payload_Of (Bd, Object.Class_Code) is
            when No_Payload => Object.Payload = None,
            when Constant_Payload =>
              Row_Within (Object.Payload, Constants'Length)
              and then
                Span_Within
                  (Constants (Offset (Object.Payload)).Raw_At, Constants (Offset (Object.Payload)).Raw_Len, Length),
            when Frames_Payload => Row_Within (Object.Payload, Frame_Rows),
            when Signal_Payload =>
              Row_Within (Object.Payload, Signals'Length)
              and then
                Span_Within
                  (Signals (Offset (Object.Payload)).Wire_Table_At,
                   Signals (Offset (Object.Payload)).Wire_Table_Len,
                   Length),
            when Primitive_Payload => Row_Within (Object.Payload, Primitives),
            when Foreign_Call_Payload => Row_Within (Object.Payload, Calls),
            when Numeric_Range_Payload => Row_Within (Object.Payload, Numerics),
            when Graph_Payload => Row_Within (Object.Payload, Graphs)));

   function Heap_Objects_Placed
     (Sections   : Container.Section_Table;
      Heaps      : Heap_Table;
      Objects    : Object_Table;
      Bounds     : Bounds_Table;
      Details    : Detail_Table;
      Constants  : Constant_Table;
      Frame_Rows : Offset;
      Signals    : Signal_Table;
      Primitives : Offset;
      Calls      : Offset;
      Numerics   : Offset;
      Graphs     : Offset) return Boolean
   is (for all Row in Heaps'Range =>
         Offset (Heaps (Row).Section) < Sections'Length
         and then
           (for all Object in Heap_First (Heaps, Row) .. Heap_End (Heaps, Row) - 1 =>
              Object in Objects'Range
              and then
                Object_Placed
                  (Objects (Object),
                   Heaps (Row).Kind = Tables.Heap_Kind'Pos (Tables.Block_Diagram),
                   Offset (Sections (Offset (Heaps (Row).Section)).Body_Len),
                   Bounds,
                   Details,
                   Constants,
                   Frame_Rows,
                   Signals,
                   Primitives,
                   Calls,
                   Numerics,
                   Graphs)));

   function Details_Placed (Details : Detail_Table; Strings : Offset; Text_Runs : Offset; Items : Offset) return Boolean
   is (for all Row in Details'Range =>
         Span_Within (Details (Row).Label_At, Details (Row).Label_Len, Strings)
         and then Span_Within (Details (Row).Help_Text_At, Details (Row).Help_Text_Len, Strings)
         and then Span_Within (Details (Row).Display_Format_At, Details (Row).Display_Format_Len, Strings)
         and then Span_Within (Details (Row).Text_Runs_First, Details (Row).Text_Runs_Count, Text_Runs)
         and then Span_Within (Details (Row).Items_First, Details (Row).Items_Count, Items));

   function Refs_Owned (Refs : Ref_Table; Objects : Offset) return Boolean is
     (for all Row in Refs'Range => Offset (Refs (Row).Owner) < Objects);

   function Items_Placed (Items : Item_Table; Strings : Offset) return Boolean is
     (for all Row in Items'Range => Span_Within (Items (Row).Text_At, Items (Row).Text_Len, Strings));

   function Selector_Strings_Placed (Rows : Selector_String_Table; Strings : Offset) return Boolean is
     (for all Row in Rows'Range => Span_Within (Rows (Row).Text_At, Rows (Row).Text_Len, Strings));

   function Constants_Placed (Constants : Constant_Table; Strings : Offset) return Boolean is
     (for all Row in Constants'Range => Span_Within (Constants (Row).Text_At, Constants (Row).Text_Len, Strings));

   function Frames_Placed (Rows : Frames_Table; Selector_Ranges : Offset; Selector_Strings : Offset) return Boolean is
     (for all Row in Rows'Range =>
        Span_Within (Rows (Row).Selector_Ranges_First, Rows (Row).Selector_Ranges_Count, Selector_Ranges)
        and then Span_Within (Rows (Row).Selector_Strings_First, Rows (Row).Selector_Strings_Count, Selector_Strings));

   function Calls_Placed (Calls : Foreign_Call_Table; Strings : Offset) return Boolean is
     (for all Row in Calls'Range =>
        Span_Within (Calls (Row).Library_Path_At, Calls (Row).Library_Path_Len, Strings)
        and then Span_Within (Calls (Row).Entry_Point_At, Calls (Row).Entry_Point_Len, Strings));

   function Names_First (Graphs : Graph_Table; Row : Offset) return Offset is (Offset (Graphs (Row).Plot_Names_First))
   with Pre => Row in Graphs'Range;

   function Names_End (Graphs : Graph_Table; Row : Offset) return Offset is
     (Offset (Graphs (Row).Plot_Names_First) + Offset (Graphs (Row).Plot_Names_Count))
   with Pre => Row in Graphs'Range;

   function Colors_First (Graphs : Graph_Table; Row : Offset) return Offset is
     (Offset (Graphs (Row).Plot_Colors_First))
   with Pre => Row in Graphs'Range;

   function Colors_End (Graphs : Graph_Table; Row : Offset) return Offset is
     (Offset (Graphs (Row).Plot_Colors_First) + Offset (Graphs (Row).Plot_Colors_Count))
   with Pre => Row in Graphs'Range;

   function Names_Tiled (Graphs : Graph_Table; Plot_Names : Offset) return Boolean is
     ((for all Row in Graphs'Range =>
         Names_First (Graphs, Row) = (if Row = 0 then 0 else Names_End (Graphs, Row - 1)))
      and then (if Graphs'Length = 0 then Plot_Names = 0 else Names_End (Graphs, Graphs'Last) = Plot_Names));

   function Colors_Tiled (Graphs : Graph_Table; Plot_Colors : Offset) return Boolean is
     ((for all Row in Graphs'Range =>
         Colors_First (Graphs, Row) = (if Row = 0 then 0 else Colors_End (Graphs, Row - 1)))
      and then (if Graphs'Length = 0 then Plot_Colors = 0 else Colors_End (Graphs, Graphs'Last) = Plot_Colors));

   function Graphs_Tiled (Graphs : Graph_Table; Plot_Names : Offset; Plot_Colors : Offset) return Boolean is
     (Names_Tiled (Graphs, Plot_Names) and then Colors_Tiled (Graphs, Plot_Colors));

   function Plot_Names_Owned (Plot_Names : Plot_Name_Table; Graphs : Offset; Strings : Offset) return Boolean is
     (for all Row in Plot_Names'Range =>
        Offset (Plot_Names (Row).Owner) < Graphs
        and then Span_Within (Plot_Names (Row).Text_At, Plot_Names (Row).Text_Len, Strings));

   function Plot_Colors_Owned (Plot_Colors : Plot_Color_Table; Graphs : Offset) return Boolean is
     (for all Row in Plot_Colors'Range => Offset (Plot_Colors (Row).Owner) < Graphs);

   function Plot_Names_Grouped (Graphs : Graph_Table; Plot_Names : Plot_Name_Table; Strings : Offset) return Boolean
   is (for all Row in Graphs'Range =>
         (for all Name in Names_First (Graphs, Row) .. Names_End (Graphs, Row) - 1 =>
            Name in Plot_Names'Range
            and then Offset (Plot_Names (Name).Owner) = Row
            and then Span_Within (Plot_Names (Name).Text_At, Plot_Names (Name).Text_Len, Strings)));

   function Plot_Colors_Grouped (Graphs : Graph_Table; Plot_Colors : Plot_Color_Table) return Boolean is
     (for all Row in Graphs'Range =>
        (for all Color in Colors_First (Graphs, Row) .. Colors_End (Graphs, Row) - 1 =>
           Color in Plot_Colors'Range and then Offset (Plot_Colors (Color).Owner) = Row));

   function Holds
     (Sections         : Container.Section_Table;
      Heaps            : Heap_Table;
      Objects          : Object_Table;
      Bounds           : Bounds_Table;
      Colors           : Color_Table;
      Details          : Detail_Table;
      Refs             : Ref_Table;
      Text_Runs        : Text_Run_Table;
      Items            : Item_Table;
      Selector_Ranges  : Selector_Range_Table;
      Selector_Strings : Selector_String_Table;
      Plot_Names       : Plot_Name_Table;
      Plot_Colors      : Plot_Color_Table;
      Constants        : Constant_Table;
      Frame_Rows       : Frames_Table;
      Signals          : Signal_Table;
      Primitives       : Primitive_Table;
      Calls            : Foreign_Call_Table;
      Numerics         : Numeric_Range_Table;
      Graphs           : Graph_Table;
      Strings          : Offset) return Boolean
   is (Heaps_Tiled (Heaps, Objects'Length, Sections'Length)
       and then Objects_Linked (Objects, Bounds'Length, Colors'Length, Details'Length, Refs'Length)
       and then Refs_Grouped (Objects, Refs)
       and then Refs_Owned (Refs, Objects'Length)
       and then
         Heap_Objects_Placed
           (Sections,
            Heaps,
            Objects,
            Bounds,
            Details,
            Constants,
            Frame_Rows'Length,
            Signals,
            Primitives'Length,
            Calls'Length,
            Numerics'Length,
            Graphs'Length)
       and then Details_Placed (Details, Strings, Text_Runs'Length, Items'Length)
       and then Items_Placed (Items, Strings)
       and then Selector_Strings_Placed (Selector_Strings, Strings)
       and then Constants_Placed (Constants, Strings)
       and then Frames_Placed (Frame_Rows, Selector_Ranges'Length, Selector_Strings'Length)
       and then Calls_Placed (Calls, Strings)
       and then Graphs_Tiled (Graphs, Plot_Names'Length, Plot_Colors'Length)
       and then Plot_Names_Grouped (Graphs, Plot_Names, Strings)
       and then Plot_Colors_Grouped (Graphs, Plot_Colors));

   function Walked
     (Sections         : Offset;
      Heaps            : Heap_Table;
      Objects          : Object_Table;
      Bounds           : Offset;
      Colors           : Offset;
      Details          : Offset;
      Refs             : Ref_Table;
      Items            : Item_Table;
      Selector_Strings : Selector_String_Table;
      Plot_Names       : Plot_Name_Table;
      Plot_Colors      : Plot_Color_Table;
      Graphs           : Graph_Table;
      Constants        : Constant_Table;
      Calls            : Foreign_Call_Table;
      Strings          : Offset) return Boolean
   is (Heaps_Tiled (Heaps, Objects'Length, Sections)
       and then Rows_Linked (Objects, Bounds, Colors, Details)
       and then Refs_Tiled (Objects, Refs'Length)
       and then Refs_Grouped (Objects, Refs)
       and then Refs_Owned (Refs, Objects'Length)
       and then Items_Placed (Items, Strings)
       and then Selector_Strings_Placed (Selector_Strings, Strings)
       and then Graphs_Tiled (Graphs, Plot_Names'Length, Plot_Colors'Length)
       and then Plot_Names_Grouped (Graphs, Plot_Names, Strings)
       and then Plot_Colors_Grouped (Graphs, Plot_Colors)
       and then Constants_Placed (Constants, Strings)
       and then Calls_Placed (Calls, Strings));

   function Checked
     (Sections         : Container.Section_Table;
      Heaps            : Heap_Table;
      Objects          : Object_Table;
      Bounds           : Bounds_Table;
      Details          : Detail_Table;
      Text_Runs        : Text_Run_Table;
      Items            : Item_Table;
      Selector_Ranges  : Selector_Range_Table;
      Selector_Strings : Selector_String_Table;
      Constants        : Constant_Table;
      Frame_Rows       : Frames_Table;
      Signals          : Signal_Table;
      Primitives       : Primitive_Table;
      Calls            : Foreign_Call_Table;
      Numerics         : Numeric_Range_Table;
      Graphs           : Graph_Table;
      Strings          : Offset) return Boolean
   is (Heap_Objects_Placed
         (Sections,
          Heaps,
          Objects,
          Bounds,
          Details,
          Constants,
          Frame_Rows'Length,
          Signals,
          Primitives'Length,
          Calls'Length,
          Numerics'Length,
          Graphs'Length)
       and then Details_Placed (Details, Strings, Text_Runs'Length, Items'Length)
       and then Frames_Placed (Frame_Rows, Selector_Ranges'Length, Selector_Strings'Length));

end Lw.Consistency;
