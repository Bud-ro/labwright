with Lw.Consistency;
with Lw.Container;
with Lw.Heap_Rows;
with Lw.Tables;

package Lw.Heap with
  Pure,
  Always_Terminates
is

   use Lw.Heap_Rows;
   use type Lw.Tables.Heap_Kind;

   subtype Heap_Table is Heap_Rows.Heap_Table;
   subtype Object_Table is Heap_Rows.Object_Table;
   subtype Bounds_Table is Heap_Rows.Bounds_Table;
   subtype Color_Table is Heap_Rows.Color_Table;
   subtype Detail_Table is Heap_Rows.Detail_Table;
   subtype Ref_Table is Heap_Rows.Ref_Table;
   subtype Text_Run_Table is Heap_Rows.Text_Run_Table;
   subtype Item_Table is Heap_Rows.Item_Table;
   subtype Selector_Range_Table is Heap_Rows.Selector_Range_Table;
   subtype Selector_String_Table is Heap_Rows.Selector_String_Table;
   subtype Plot_Name_Table is Heap_Rows.Plot_Name_Table;
   subtype Plot_Color_Table is Heap_Rows.Plot_Color_Table;
   subtype Constant_Table is Heap_Rows.Constant_Table;
   subtype Frames_Table is Heap_Rows.Frames_Table;
   subtype Signal_Table is Heap_Rows.Signal_Table;
   subtype Primitive_Table is Heap_Rows.Primitive_Table;
   subtype Foreign_Call_Table is Heap_Rows.Foreign_Call_Table;
   subtype Numeric_Range_Table is Heap_Rows.Numeric_Range_Table;
   subtype Graph_Table is Heap_Rows.Graph_Table;
   subtype Numeric_Range_Row is Heap_Rows.Numeric_Range_Row;
   subtype Numeric_Range_Rows is Heap_Rows.Numeric_Range_Rows;

   Max_Rows : constant := 2 ** 31 - 1;
   Max_Walked : constant := U32_Last;

   subtype Row_Index is Offset range 0 .. Max_Rows - 1;
   subtype Total is Offset range 0 .. Max_Walked;

   type Payload_State (Class : Payload_Class := No_Payload) is record
      case Class is
         when No_Payload =>
            null;

         when Constant_Payload =>
            Constant_Value : Tables.Bd_Constant_Row;

         when Frames_Payload =>
            Frames : Tables.Bd_Frames_Row;

         when Signal_Payload =>
            Signal : Tables.Bd_Signal_Row;

         when Primitive_Payload =>
            Primitive : Tables.Bd_Primitive_Row;

         when Foreign_Call_Payload =>
            Call : Tables.Bd_Foreign_Call_Row;

         when Numeric_Range_Payload =>
            Numeric : Numeric_Range_Row;

         when Graph_Payload =>
            Graph : Tables.Fp_Graph_Row;
      end case;
   end record;

   type Object_State is record
      Object  : Tables.Object_Row;
      Color   : Tables.Object_Color_Row;
      Detail  : Tables.Object_Detail_Row;
      Payload : Payload_State;
      Top     : U32;
      Left    : U32;
   end record;

   type Frame is record
      Row         : Row_Index;
      Parent      : I32;
      Base_Groups : Offset;
      State       : Object_State;
   end record with
     Predicate => I64 (Frame.Parent) in None .. Frame.Row - 1;

   type Frame_Array is array (Position range <>) of Frame;

   type Tally is record
      Heaps            : Total;
      Objects          : Total;
      Bounds           : Total;
      Colors           : Total;
      Details          : Total;
      Refs             : Total;
      Text_Runs        : Total;
      Items            : Total;
      Selector_Ranges  : Total;
      Selector_Strings : Total;
      Plot_Names       : Total;
      Plot_Colors      : Total;
      Constants        : Total;
      Frame_Rows       : Total;
      Signals          : Total;
      Primitives       : Total;
      Calls            : Total;
      Numerics         : Total;
      Graphs           : Total;
      Strings          : Total;
   end record;

   No_Rows : constant Tally := (others => 0);

   function Within (C : Tally; Limit : Offset) return Boolean is
     (Limit <= Max_Walked
      and then Tables.Min_Record_Bytes * C.Heaps <= Limit
      and then Tables.Min_Object_Bytes * C.Objects <= Limit
      and then Tables.Min_Record_Bytes * C.Bounds <= Limit
      and then Tables.Min_Record_Bytes * C.Colors <= Limit
      and then Tables.Min_Record_Bytes * C.Details <= Limit
      and then Tables.Min_Record_Bytes * C.Refs <= Limit
      and then Tables.Min_Record_Bytes * C.Text_Runs <= Limit
      and then Tables.Min_Record_Bytes * C.Items <= Limit
      and then Tables.Min_Record_Bytes * C.Selector_Ranges <= Limit
      and then Tables.Min_Record_Bytes * C.Selector_Strings <= Limit
      and then Tables.Min_Record_Bytes * C.Plot_Names <= Limit
      and then Tables.Min_Record_Bytes * C.Plot_Colors <= Limit
      and then Tables.Min_Record_Bytes * C.Constants <= Limit
      and then Tables.Min_Record_Bytes * C.Frame_Rows <= Limit
      and then Tables.Min_Record_Bytes * C.Signals <= Limit
      and then Tables.Min_Record_Bytes * C.Primitives <= Limit
      and then Tables.Min_Record_Bytes * C.Calls <= Limit
      and then Tables.Min_Record_Bytes * C.Numerics <= Limit
      and then Tables.Min_Record_Bytes * C.Graphs <= Limit
      and then C.Strings <= Limit);

   function Walk_Budget (File_Length : Offset; Inflated_Length : Offset) return Offset is
     (Offset'Min (File_Length + Inflated_Length, Max_Walked))
   with Pre => File_Length <= Tables.Max_File_Bytes and then Inflated_Length <= Tables.Max_Inflated_Bytes;

   First_Stack_Depth : constant := 64;
   Row_Slack : constant := 8;
   Bytes_Per_Object : constant := 24;
   Bytes_Per_Bounds : constant := 64;
   Bytes_Per_Color : constant := 80;
   Bytes_Per_Detail : constant := 160;
   Bytes_Per_Ref : constant := 40;
   Bytes_Per_Text_Run : constant := 96;
   Bytes_Per_Item : constant := 32;
   Bytes_Per_Selector_Row : constant := 512;
   Bytes_Per_Plot_Row : constant := 240;
   Bytes_Per_Constant : constant := 512;
   Bytes_Per_Frames : constant := 1024;
   Bytes_Per_Signal : constant := 192;
   Bytes_Per_Primitive : constant := 512;
   Bytes_Per_Foreign_Call : constant := 1024;
   Bytes_Per_Numeric_Range : constant := 512;
   Bytes_Per_Graph : constant := 4096;

   procedure Measure (Rows : Container.Section_Table; Budget : Total; Heap_Bytes : out Total; Sections : out Offset)
   with Post => Heap_Bytes <= Budget and then Sections <= Rows'Length;

   function Estimate (Heap_Bytes : Total; Sections : Total) return Tally is
     (if Heap_Bytes = 0
      then No_Rows
      else
        (Heaps            => Sections,
         Objects          => Heap_Bytes / Bytes_Per_Object + Row_Slack,
         Bounds           => Heap_Bytes / Bytes_Per_Bounds + Row_Slack,
         Colors           => Heap_Bytes / Bytes_Per_Color + Row_Slack,
         Details          => Heap_Bytes / Bytes_Per_Detail + Row_Slack,
         Refs             => Heap_Bytes / Bytes_Per_Ref + Row_Slack,
         Text_Runs        => Heap_Bytes / Bytes_Per_Text_Run + Row_Slack,
         Items            => Heap_Bytes / Bytes_Per_Item + Row_Slack,
         Selector_Ranges  => Heap_Bytes / Bytes_Per_Selector_Row + Row_Slack,
         Selector_Strings => Heap_Bytes / Bytes_Per_Selector_Row + Row_Slack,
         Plot_Names       => Heap_Bytes / Bytes_Per_Plot_Row + Row_Slack,
         Plot_Colors      => Heap_Bytes / Bytes_Per_Plot_Row + Row_Slack,
         Constants        => Heap_Bytes / Bytes_Per_Constant + Row_Slack,
         Frame_Rows       => Heap_Bytes / Bytes_Per_Frames + Row_Slack,
         Signals          => Heap_Bytes / Bytes_Per_Signal + Row_Slack,
         Primitives       => Heap_Bytes / Bytes_Per_Primitive + Row_Slack,
         Calls            => Heap_Bytes / Bytes_Per_Foreign_Call + Row_Slack,
         Numerics         => Heap_Bytes / Bytes_Per_Numeric_Range + Row_Slack,
         Graphs           => Heap_Bytes / Bytes_Per_Graph + Row_Slack,
         Strings          => Heap_Bytes));

   function Sources_Owned
     (Refs : Ref_Table; Plot_Names : Plot_Name_Table; Plot_Colors : Plot_Color_Table; C : Tally) return Boolean
   with
     Ghost,
     Post =>
       Sources_Owned'Result
       = ((for all R in 0 .. Offset'Min (C.Refs, Refs'Length) - 1 => Offset (Refs (R).Owner) < C.Objects)
          and then
            (for all R in 0 .. Offset'Min (C.Plot_Names, Plot_Names'Length) - 1 =>
               Offset (Plot_Names (R).Owner) < C.Graphs
               and then Consistency.Span_Within (Plot_Names (R).Text_At, Plot_Names (R).Text_Len, C.Strings))
          and then
            (for all R in 0 .. Offset'Min (C.Plot_Colors, Plot_Colors'Length) - 1 =>
               Offset (Plot_Colors (R).Owner) < C.Graphs));

   function Stack_Bound (Rows : Container.Section_Table) return Offset with
     Post => Stack_Bound'Result in 1 .. U32_Last / Tables.Min_Object_Bytes + 1;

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
   with
     Relaxed_Initialization => Stack,
     Pre  =>
       Stack'First = 0
       and then File'Length <= Tables.Max_File_Bytes
       and then Rows'Length <= Max_Rows
       and then Inflated_Length <= Tables.Max_Inflated_Bytes
       and then Inflated_Length <= Inflated'Length,
     Post =>
       Within (C, Walk_Budget (File'Length, Inflated_Length))
       and then (if Stack'Length >= Stack_Bound (Rows) then not Stack_Overflow)
       and then
         (if not Stack_Overflow and then C.Heaps <= Heaps'Length
          then Consistency.Heaps_Tiled (Heaps (0 .. C.Heaps - 1), C.Objects, Rows'Length))
       and then (if C.Items <= Items'Length then Consistency.Items_Placed (Items (0 .. C.Items - 1), C.Strings))
       and then
         (if C.Selector_Strings <= Selector_Strings'Length
          then
            Consistency.Selector_Strings_Placed (Selector_Strings (0 .. C.Selector_Strings - 1), C.Strings))
       and then
         (if not Stack_Overflow and then C.Objects <= Objects'Length
          then Consistency.Rows_Linked (Objects (0 .. C.Objects - 1), C.Bounds, C.Colors, C.Details))
       and then
         (if not Stack_Overflow and then C.Constants <= Constants'Length
          then Consistency.Constants_Placed (Constants (0 .. C.Constants - 1), C.Strings))
       and then
         (if not Stack_Overflow and then C.Calls <= Calls'Length
          then Consistency.Calls_Placed (Calls (0 .. C.Calls - 1), C.Strings))
       and then Sources_Owned (Refs, Plot_Names, Plot_Colors, C);

   procedure Sources_Are_Owned
     (Refs : Ref_Table; Plot_Names : Plot_Name_Table; Plot_Colors : Plot_Color_Table; C : Tally)
   with
     Ghost,
     Pre  =>
       C.Refs <= Refs'Length
       and then C.Plot_Names <= Plot_Names'Length
       and then C.Plot_Colors <= Plot_Colors'Length
       and then Sources_Owned (Refs, Plot_Names, Plot_Colors, C),
     Post =>
       Consistency.Refs_Owned (Refs (0 .. C.Refs - 1), C.Objects)
       and then Consistency.Plot_Names_Owned (Plot_Names (0 .. C.Plot_Names - 1), C.Graphs, C.Strings)
       and then Consistency.Plot_Colors_Owned (Plot_Colors (0 .. C.Plot_Colors - 1), C.Graphs);

end Lw.Heap;
