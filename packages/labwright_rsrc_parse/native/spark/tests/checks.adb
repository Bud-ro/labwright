with Harness;   use Harness;
with Lw.Container;
with Lw.Octets;
with Lw.Tables; use Lw.Tables;

package body Checks is

   Sign_Bit : constant U32 := 2 ** 31;
   Word_Span : constant := 2 ** 32;

   procedure Require (Condition : Boolean; Message : String) is
   begin
      if not Condition then
         raise Inconsistent with Message;
      end if;
   end Require;

   function Scalar_Size (Kind : Scalar) return Offset is
     (case Kind is
        when Scalar_U8 => 1,
        when Scalar_U16 | Scalar_I16 => Octets.U16_Size,
        when Scalar_U32 | Scalar_I32 => Octets.U32_Size,
        when Scalar_F64 => Octets.U64_Size);

   function Signed (Value : U32) return I64 is (if Value >= Sign_Bit then I64 (Value) - Word_Span else I64 (Value));

   function Rows (Doc : Bytes; Column : Column_Id) return Offset renames Column_Length;

   function Value (Doc : Bytes; Column : Column_Id; Row : Offset) return Offset is (Offset (Cell (Doc, Column, Row)));

   procedure Spans_Within (Doc : Bytes; First : Column_Id; Count : Column_Id; Limit : Offset; Message : String) is
   begin
      for Row in 0 .. Rows (Doc, First) - 1 loop
         Require (Value (Doc, First, Row) + Value (Doc, Count, Row) <= Limit, Message);
      end loop;
   end Spans_Within;

   procedure Check_Doc (Doc : Bytes) is
      File_Length     : Offset;
      Inflated_Length : Offset;
      Strings         : Offset;
      Objects         : Offset;
      Refs            : Offset := 0;
   begin
      Require (Doc'Length >= Octets.U64_Size and then Offset (Octets.Host_U64 (Doc, 0)) = Doc'Length,
               "the header misstates the block");
      for Column in Column_Id loop
         declare
            Size  : constant Offset := Scalar_Size (Column_Scalar (Column));
            Start : constant Offset := Column_At (Doc, Column);
            Bytes : constant Offset := Column_Length (Doc, Column) * Size;
         begin
            Require (Start mod Size = 0, "a column is misaligned");
            Require (Start + Bytes <= Doc'Length, "a column leaves the block");
            for I in Start .. Start + Bytes - 1 loop
               Column_Sum := Column_Sum + U64 (Doc (I));
            end loop;
         end;
      end loop;
      File_Length := Rows (Doc, Col_Arena_File);
      Inflated_Length := Rows (Doc, Col_Arena_Inflated);
      Strings := Rows (Doc, Col_Arena_Strings);
      Objects := Rows (Doc, Col_Object_Oid);
      Spans_Within (Doc, Col_Section_Stored_At, Col_Section_Stored_Len, File_Length, "a stored span leaves the file");
      for Row in 0 .. Rows (Doc, Col_Section_Body_At) - 1 loop
         Require
           (Value (Doc, Col_Section_Body_At, Row) + Value (Doc, Col_Section_Body_Len, Row)
            <= (if Cell (Doc, Col_Section_Compressed, Row) /= 0 then Inflated_Length else File_Length),
            "a body span leaves its arena");
      end loop;
      Spans_Within (Doc, Col_Section_Name_At, Col_Section_Name_Len, File_Length, "a section name leaves the file");
      for Row in 0 .. Rows (Doc, Col_Section_Name_Len) - 1 loop
         if Cell (Doc, Col_Section_Name_Len, Row) /= 0 then
            Require
              (Cell (Doc, Col_Section_Name_Offset, Row) /= Container.Unnamed
               and then
                 U32 (Arena (Doc, Col_Arena_File) (Value (Doc, Col_Section_Name_At, Row) - 1))
                 = Cell (Doc, Col_Section_Name_Len, Row),
               "a section name is not the string its descriptor names");
         end if;
      end loop;
      Require (Inflated_Length <= Max_Inflated_Bytes, "the inflated arena passes its bound");
      Spans_Within
        (Doc, Col_Object_Detail_Label_At, Col_Object_Detail_Label_Len, Strings, "a text span leaves the strings");
      Spans_Within
        (Doc,
         Col_Object_Detail_Help_Text_At,
         Col_Object_Detail_Help_Text_Len,
         Strings,
         "a text span leaves the strings");
      Spans_Within
        (Doc,
         Col_Object_Detail_Display_Format_At,
         Col_Object_Detail_Display_Format_Len,
         Strings,
         "a text span leaves the strings");
      Spans_Within
        (Doc,
         Col_Object_Detail_Text_Runs_First,
         Col_Object_Detail_Text_Runs_Count,
         Rows (Doc, Col_Text_Run_Start),
         "a text run range leaves the table");
      Spans_Within
        (Doc,
         Col_Object_Detail_Items_First,
         Col_Object_Detail_Items_Count,
         Rows (Doc, Col_Item_Text_At),
         "an item range leaves the table");
      for Row in 0 .. Objects - 1 loop
         Require
           (Value (Doc, Col_Object_Refs_End, Row) >= Refs
            and then Value (Doc, Col_Object_Refs_End, Row) <= Rows (Doc, Col_Ref_Owner),
            "a ref range leaves the table");
         Refs := Value (Doc, Col_Object_Refs_End, Row);
         Require (Signed (Cell (Doc, Col_Object_Parent, Row)) < Row, "a parent does not precede its child");
         Require
           (Signed (Cell (Doc, Col_Object_Bounds, Row)) < Rows (Doc, Col_Object_Bounds_Offset),
            "a bounds row leaves the table");
         Require
           (Signed (Cell (Doc, Col_Object_Color, Row)) < Rows (Doc, Col_Object_Color_Present),
            "a colour row leaves the table");
         Require
           (Signed (Cell (Doc, Col_Object_Detail, Row)) < Rows (Doc, Col_Object_Detail_Present),
            "a detail row leaves the table");
      end loop;
      Require (Refs = Rows (Doc, Col_Ref_Owner), "the objects do not account for every ref");
      Require (Strings <= File_Length + Inflated_Length, "the strings outgrow the heaps");
      Require (Objects <= (File_Length + Inflated_Length) / Min_Object_Bytes, "the objects outgrow the heaps");
      Spans_Within (Doc, Col_Heap_Objects_First, Col_Heap_Objects_Count, Objects, "a heap's objects leave the table");
      Spans_Within (Doc, Col_Item_Text_At, Col_Item_Text_Len, Strings, "an item leaves the strings");
      Spans_Within
        (Doc, Col_Selector_String_Text_At, Col_Selector_String_Text_Len, Strings, "a selector string leaves the strings");
      Spans_Within (Doc, Col_Plot_Name_Text_At, Col_Plot_Name_Text_Len, Strings, "a plot name leaves the strings");
      Spans_Within
        (Doc,
         Col_Bd_Frames_Selector_Ranges_First,
         Col_Bd_Frames_Selector_Ranges_Count,
         Rows (Doc, Col_Selector_Range_Low),
         "a selector range leaves the table");
      Spans_Within
        (Doc,
         Col_Bd_Frames_Selector_Strings_First,
         Col_Bd_Frames_Selector_Strings_Count,
         Rows (Doc, Col_Selector_String_Text_At),
         "a selector string range leaves the table");
      Spans_Within
        (Doc,
         Col_Fp_Graph_Plot_Names_First,
         Col_Fp_Graph_Plot_Names_Count,
         Rows (Doc, Col_Plot_Name_Text_At),
         "a plot name range leaves the table");
      Spans_Within
        (Doc,
         Col_Fp_Graph_Plot_Colors_First,
         Col_Fp_Graph_Plot_Colors_Count,
         Rows (Doc, Col_Plot_Color_Rgb),
         "a plot color range leaves the table");
   end Check_Doc;

end Checks;
