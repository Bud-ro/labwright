with Lw.Records;

package body Lw.Document is

   use Lw.Octets;
   use Lw.Tables;

   type Width is (Eight_Bytes, Four_Bytes, Two_Bytes, One_Byte);

   function Scalar_Width (Kind : Scalar) return Width is
     (case Kind is
        when Scalar_U8 => One_Byte,
        when Scalar_U16 | Scalar_I16 => Two_Bytes,
        when Scalar_U32 | Scalar_I32 => Four_Bytes,
        when Scalar_F64 => Eight_Bytes);

   function Width_Bytes (W : Width) return Offset is
     (case W is
        when Eight_Bytes => U64_Size,
        when Four_Bytes => U32_Size,
        when Two_Bytes => U16_Size,
        when One_Byte => 1);

   function Aligned (Size : Offset; Alignment : Offset) return Offset is
     ((Size + Alignment - 1) / Alignment * Alignment)
   with
     Pre  => Alignment in 1 .. Max_Scalar_Bytes and then Size <= Max_Document_Bytes,
     Post => Aligned'Result >= Size and then Aligned'Result < Size + Alignment;

   function Counted (L : Layout; Counts : Table_Counts; Column : Table_Column_Id) return Boolean is
     (L.Lengths (Column) = Counts (Column_Table (Column)));

   procedure Place (L : in out Layout; Column : Column_Id; Alignment : Offset; Count : Offset; Fits : out Boolean) with
     Pre  => Well_Formed (L) and then Alignment in 1 .. Max_Scalar_Bytes,
     Post =>
       Well_Formed (L)
       and then
         (if Fits
          then
            L.Lengths (Column) = Count
            and then (for all D in Column_Id => (if D /= Column then L.Lengths (D) = L.Lengths'Old (D)))
          else L.Lengths = L.Lengths'Old)
   is
      Next  : Offset;
      Extra : Offset;
   begin
      Fits := False;
      if Count > Max_Length then
         return;
      end if;
      Next := Aligned (L.Size, Alignment);
      Extra := Scalar_Bytes (Column_Scalar (Column), Count);
      if Extra > Max_Document_Bytes - Next then
         return;
      end if;
      L.Gaps (Column) := Next - L.Size;
      L.Offsets (Column) := Next;
      L.Lengths (Column) := Count;
      L.Size := Next + Extra;
      Fits := True;
   end Place;

   procedure Compute
     (Counts          : Table_Counts;
      File_Length     : Offset;
      Inflated_Length : Offset;
      Strings_Length  : Offset;
      L               : out Layout;
      Fits            : out Boolean)
   is
      Start  : Table_Column_Id := Table_Column_Id'First;
      Finish : Table_Column_Id;
   begin
      L :=
        (Offsets => [others => Header_Bytes],
         Lengths => [others => 0],
         Gaps    => [others => 0],
         Size    => Header_Bytes);
      loop
         pragma Loop_Invariant (Well_Formed (L));
         pragma Loop_Invariant (for all D in Table_Column_Id => (if D < Start then Counted (L, Counts, D)));
         pragma Loop_Variant (Increases => Column_Id'Pos (Start));
         Finish := Start;
         while Finish < Table_Column_Id'Last and then Column_Table (Column_Id'Succ (Finish)) = Column_Table (Start) loop
            pragma Loop_Invariant (Finish >= Start);
            pragma Loop_Variant (Increases => Column_Id'Pos (Finish));
            Finish := Column_Id'Succ (Finish);
         end loop;
         for W in Width loop
            pragma Loop_Invariant (Well_Formed (L));
            pragma Loop_Invariant (for all D in Table_Column_Id => (if D < Start then Counted (L, Counts, D)));
            pragma Loop_Invariant
              (for all D in Start .. Finish => (if Scalar_Width (Column_Scalar (D)) < W then Counted (L, Counts, D)));
            for C in Start .. Finish loop
               pragma Loop_Invariant (Well_Formed (L));
               pragma Loop_Invariant (for all D in Table_Column_Id => (if D < Start then Counted (L, Counts, D)));
               pragma Loop_Invariant
                 (for all D in Start .. Finish =>
                    (if Scalar_Width (Column_Scalar (D)) < W then Counted (L, Counts, D)));
               pragma Loop_Invariant
                 (for all D in Start .. Finish =>
                    (if Scalar_Width (Column_Scalar (D)) = W and then D < C then Counted (L, Counts, D)));
               if Scalar_Width (Column_Scalar (C)) = W then
                  Place (L, C, Width_Bytes (W), Counts (Column_Table (C)), Fits);
                  if not Fits then
                     return;
                  end if;
               end if;
            end loop;
         end loop;
         exit when Finish = Table_Column_Id'Last;
         Start := Column_Id'Succ (Finish);
      end loop;
      Place (L, Col_Arena_File, 1, File_Length, Fits);
      if not Fits then
         return;
      end if;
      Place (L, Col_Arena_Inflated, 1, Inflated_Length, Fits);
      if not Fits then
         return;
      end if;
      Place (L, Col_Arena_Strings, 1, Strings_Length, Fits);
   end Compute;

   function Sealable (L : Layout; Block : Bytes) return Boolean is (Well_Formed (L) and then L.Size = Block'Length);

   procedure Recall_Placed (L : Layout; Column : Column_Id) with
     Ghost,
     Pre  => Well_Formed (L),
     Post => Placed (L, Column)
   is
   begin
      null;
   end Recall_Placed;

   procedure Put_U8 (Block : in out Bytes; L : Layout; Column : Column_Id; Row : Offset; Value : U8) with
     Inline,
     Pre  => Sealable (L, Block) and then Column_Scalar (Column) = Scalar_U8 and then Row < L.Lengths (Column),
     Post =>
       Block (L.Offsets (Column) + Row) = Value
       and then Unchanged_Outside (Block'Old, Block, L.Offsets (Column) + Row, 1)
   is
   begin
      Recall_Placed (L, Column);
      Block (L.Offsets (Column) + Row) := Value;
   end Put_U8;

   procedure Put_U16 (Block : in out Bytes; L : Layout; Column : Column_Id; Row : Offset; Value : U16) with
     Inline,
     Pre  =>
       Sealable (L, Block)
       and then Column_Scalar (Column) in Scalar_U16 | Scalar_I16
       and then Row < L.Lengths (Column),
     Post =>
       Host_U16 (Block, L.Offsets (Column) + U16_Size * Row) = Value
       and then Unchanged_Outside (Block'Old, Block, L.Offsets (Column) + U16_Size * Row, U16_Size)
   is
   begin
      Recall_Placed (L, Column);
      Put_Host_U16 (Block, L.Offsets (Column) + U16_Size * Row, Value);
   end Put_U16;

   procedure Put_U32 (Block : in out Bytes; L : Layout; Column : Column_Id; Row : Offset; Value : U32) with
     Inline,
     Pre  =>
       Sealable (L, Block)
       and then Column_Scalar (Column) in Scalar_U32 | Scalar_I32
       and then Row < L.Lengths (Column),
     Post =>
       Host_U32 (Block, L.Offsets (Column) + U32_Size * Row) = Value
       and then Unchanged_Outside (Block'Old, Block, L.Offsets (Column) + U32_Size * Row, U32_Size)
   is
   begin
      Recall_Placed (L, Column);
      Put_Host_U32 (Block, L.Offsets (Column) + U32_Size * Row, Value);
   end Put_U32;

   procedure Put_U64 (Block : in out Bytes; L : Layout; Column : Column_Id; Row : Offset; Value : U64) with
     Inline,
     Pre  => Sealable (L, Block) and then Column_Scalar (Column) = Scalar_F64 and then Row < L.Lengths (Column),
     Post =>
       Host_U64 (Block, L.Offsets (Column) + U64_Size * Row) = Value
       and then Unchanged_Outside (Block'Old, Block, L.Offsets (Column) + U64_Size * Row, U64_Size)
   is
   begin
      Recall_Placed (L, Column);
      Put_Host_U64 (Block, L.Offsets (Column) + U64_Size * Row, Value);
   end Put_U64;

   procedure Write_Header (Block : in out Bytes; L : Layout) with
     Pre => Sealable (L, Block)
   is
   begin
      Put_Host_U64 (Block, Size_At, U64 (L.Size));
      for C in Column_Id loop
         Put_Host_U64 (Block, Column_Offsets_At + U64_Size * Column_Id'Pos (C), U64 (L.Offsets (C)));
         Put_Host_U64 (Block, Column_Lengths_At + U64_Size * Column_Id'Pos (C), U64 (L.Lengths (C)));
      end loop;
   end Write_Header;

   procedure Zero_Gaps (Block : in out Bytes; L : Layout) with
     Pre => Sealable (L, Block)
   is
   begin
      for C in Column_Id loop
         Recall_Placed (L, C);
         Fill_Zero (Block, L.Offsets (C) - L.Gaps (C), L.Gaps (C));
      end loop;
   end Zero_Gaps;

   procedure Write_Container (Block : in out Bytes; L : Layout; File : Bytes; H : Container.Header; Own : Offset) with
     Pre =>
       Sealable (L, Block)
       and then Container.Valid_Header (File, H)
       and then (for all C in Col_Container_Format_Version .. Col_Container_Own_Sections => L.Lengths (C) = 1)
   is
      Name_At     : Offset;
      Name_Length : Offset;
   begin
      Container.Vi_Name (File, H.Info_Offset, Name_At, Name_Length);
      Put_U16 (Block, L, Col_Container_Format_Version, 0, Be16 (File, Container.Format_Version_At));
      Put_U32 (Block, L, Col_Container_File_Type, 0, Be32 (File, Container.File_Type_At));
      Put_U32 (Block, L, Col_Container_Creator, 0, Be32 (File, Container.Creator_At));
      Put_U32 (Block, L, Col_Container_Info_Offset, 0, U32 (H.Info_Offset));
      Put_U32 (Block, L, Col_Container_Info_Size, 0, Be32 (File, Container.Info_Size_At));
      Put_U32 (Block, L, Col_Container_Data_Offset, 0, U32 (H.Data_Offset));
      Put_U32 (Block, L, Col_Container_Data_Size, 0, U32 (H.Data_Size));
      Put_U32 (Block, L, Col_Container_Name_At, 0, U32 (Name_At));
      Put_U32 (Block, L, Col_Container_Name_Len, 0, U32 (Name_Length));
      Put_U32 (Block, L, Col_Container_Own_Sections, 0, U32 (Own mod (U32_Last + 1)));
   end Write_Container;

   procedure Write_Blocks (Block : in out Bytes; L : Layout; File : Bytes; H : Container.Header) with
     Pre =>
       Sealable (L, Block)
       and then Container.Valid_Header (File, H)
       and then (for all C in Col_Block_Tag .. Col_Block_Desc_Rel => L.Lengths (C) = H.Block_Count)
   is
      Entry_At : Offset;
   begin
      for Row in 0 .. H.Block_Count - 1 loop
         Entry_At := H.Entries + Row * Container.Block_Entry_Size;
         Put_U32 (Block, L, Col_Block_Tag, Row, Be32 (File, Entry_At + Container.Block_Tag_At));
         Put_U32
           (Block,
            L,
            Col_Block_Section_Count_Minus1,
            Row,
            Be32 (File, Entry_At + Container.Block_Section_Count_Minus1_At));
         Put_U32 (Block, L, Col_Block_Desc_Rel, Row, Be32 (File, Entry_At + Container.Block_Desc_Rel_At));
      end loop;
   end Write_Blocks;

   procedure Write_Sections (Block : in out Bytes; L : Layout; Rows : Container.Section_Table) with
     Pre => Sealable (L, Block) and then (for all C in Col_Section_Tag .. Col_Section_Compressed => L.Lengths (C) = Rows'Length)
   is
   begin
      for Row in Rows'Range loop
         Put_U32 (Block, L, Col_Section_Tag, Row, Rows (Row).Tag);
         Put_U32 (Block, L, Col_Section_Index, Row, Rows (Row).Index);
         Put_U8 (Block, L, Col_Section_Space, Row, Rows (Row).Space);
         Put_U32 (Block, L, Col_Section_Sec_Rel, Row, Rows (Row).Sec_Rel);
         Put_U32 (Block, L, Col_Section_Stored_At, Row, Rows (Row).Stored_At);
         Put_U32 (Block, L, Col_Section_Stored_Len, Row, Rows (Row).Stored_Len);
         Put_U32 (Block, L, Col_Section_Body_At, Row, Rows (Row).Body_At);
         Put_U32 (Block, L, Col_Section_Body_Len, Row, Rows (Row).Body_Len);
         Put_U8 (Block, L, Col_Section_Compressed, Row, Rows (Row).Compressed);
      end loop;
   end Write_Sections;

   procedure Write_Heaps (Block : in out Bytes; L : Layout; Rows : Heap.Heap_Table) with
     Pre =>
       Sealable (L, Block)
       and then (for all C in Col_Heap_Section .. Col_Heap_Objects_Count => L.Lengths (C) = Rows'Length)
   is
   begin
      for Row in Rows'Range loop
         Put_U32 (Block, L, Col_Heap_Section, Row, Rows (Row).Section);
         Put_U8 (Block, L, Col_Heap_Kind, Row, Rows (Row).Kind);
         Put_U32 (Block, L, Col_Heap_Objects_First, Row, Rows (Row).Objects_First);
         Put_U32 (Block, L, Col_Heap_Objects_Count, Row, Rows (Row).Objects_Count);
      end loop;
   end Write_Heaps;

   procedure Write_Objects (Block : in out Bytes; L : Layout; Rows : Heap.Object_Table) with
     Pre =>
       Sealable (L, Block)
       and then (for all C in Col_Object_Present .. Col_Object_Detail => L.Lengths (C) = Rows'Length)
   is
   begin
      for Row in Rows'Range loop
         Put_U8 (Block, L, Col_Object_Present, Row, Rows (Row).Present);
         Put_U32 (Block, L, Col_Object_Oid, Row, Rows (Row).Oid);
         Put_U16 (Block, L, Col_Object_Class_Code, Row, Rows (Row).Class_Code);
         Put_U32 (Block, L, Col_Object_Parent, Row, Records.To_U32 (Rows (Row).Parent));
         Put_U32 (Block, L, Col_Object_Offset, Row, Rows (Row).Offset);
         Put_U32 (Block, L, Col_Object_End, Row, Rows (Row).End_Field);
         Put_U8 (Block, L, Col_Object_Type_Evidence, Row, Rows (Row).Type_Evidence);
         Put_U32 (Block, L, Col_Object_Term_Count, Row, Rows (Row).Term_Count);
         Put_U32 (Block, L, Col_Object_Obj_Flags, Row, Rows (Row).Obj_Flags);
         Put_U32 (Block, L, Col_Object_Type_Desc_Idx, Row, Rows (Row).Type_Desc_Idx);
         Put_U16 (Block, L, Col_Object_Term_Bounds_Top, Row, Records.To_U16 (Rows (Row).Term_Bounds_Top));
         Put_U16 (Block, L, Col_Object_Term_Bounds_Left, Row, Records.To_U16 (Rows (Row).Term_Bounds_Left));
         Put_U16 (Block, L, Col_Object_Term_Bounds_Bottom, Row, Records.To_U16 (Rows (Row).Term_Bounds_Bottom));
         Put_U16 (Block, L, Col_Object_Term_Bounds_Right, Row, Records.To_U16 (Rows (Row).Term_Bounds_Right));
         Put_U32 (Block, L, Col_Object_Refs_End, Row, Rows (Row).Refs_End);
         Put_U32 (Block, L, Col_Object_Payload, Row, Records.To_U32 (Rows (Row).Payload));
         Put_U32 (Block, L, Col_Object_Bounds, Row, Records.To_U32 (Rows (Row).Bounds));
         Put_U32 (Block, L, Col_Object_Color, Row, Records.To_U32 (Rows (Row).Color));
         Put_U32 (Block, L, Col_Object_Detail, Row, Records.To_U32 (Rows (Row).Detail));
      end loop;
   end Write_Objects;

   procedure Write_Bounds (Block : in out Bytes; L : Layout; Rows : Heap.Bounds_Table) with
     Pre =>
       Sealable (L, Block)
       and then (for all C in Col_Object_Bounds_Bounds_Top .. Col_Object_Bounds_Offset => L.Lengths (C) = Rows'Length)
   is
   begin
      for Row in Rows'Range loop
         Put_U16 (Block, L, Col_Object_Bounds_Bounds_Top, Row, Records.To_U16 (Rows (Row).Bounds_Top));
         Put_U16 (Block, L, Col_Object_Bounds_Bounds_Left, Row, Records.To_U16 (Rows (Row).Bounds_Left));
         Put_U16 (Block, L, Col_Object_Bounds_Bounds_Bottom, Row, Records.To_U16 (Rows (Row).Bounds_Bottom));
         Put_U16 (Block, L, Col_Object_Bounds_Bounds_Right, Row, Records.To_U16 (Rows (Row).Bounds_Right));
         Put_U32 (Block, L, Col_Object_Bounds_Abs_Bounds_Top, Row, Records.To_U32 (Rows (Row).Abs_Bounds_Top));
         Put_U32 (Block, L, Col_Object_Bounds_Abs_Bounds_Left, Row, Records.To_U32 (Rows (Row).Abs_Bounds_Left));
         Put_U32 (Block, L, Col_Object_Bounds_Abs_Bounds_Bottom, Row, Records.To_U32 (Rows (Row).Abs_Bounds_Bottom));
         Put_U32 (Block, L, Col_Object_Bounds_Abs_Bounds_Right, Row, Records.To_U32 (Rows (Row).Abs_Bounds_Right));
         Put_U32 (Block, L, Col_Object_Bounds_Offset, Row, Rows (Row).Offset);
      end loop;
   end Write_Bounds;

   procedure Write_Colors (Block : in out Bytes; L : Layout; Rows : Heap.Color_Table) with
     Pre =>
       Sealable (L, Block)
       and then (for all C in Col_Object_Color_Present .. Col_Object_Color_Chrome_Rgb => L.Lengths (C) = Rows'Length)
   is
   begin
      for Row in Rows'Range loop
         Put_U8 (Block, L, Col_Object_Color_Present, Row, Rows (Row).Present);
         Put_U32 (Block, L, Col_Object_Color_Bg_Rgb, Row, Rows (Row).Bg_Rgb);
         Put_U32 (Block, L, Col_Object_Color_Fg_Rgb, Row, Rows (Row).Fg_Rgb);
         Put_U32 (Block, L, Col_Object_Color_Content_Rgb, Row, Rows (Row).Content_Rgb);
         Put_U32 (Block, L, Col_Object_Color_Chrome_Rgb, Row, Rows (Row).Chrome_Rgb);
      end loop;
   end Write_Colors;

   procedure Write_Details (Block : in out Bytes; L : Layout; Rows : Heap.Detail_Table) with
     Pre =>
       Sealable (L, Block)
       and then (for all C in Col_Object_Detail_Present .. Col_Object_Detail_Con_Num => L.Lengths (C) = Rows'Length)
   is
   begin
      for Row in Rows'Range loop
         Put_U8 (Block, L, Col_Object_Detail_Present, Row, Rows (Row).Present);
         Put_U32 (Block, L, Col_Object_Detail_Label_Offset, Row, Rows (Row).Label_Offset);
         Put_U32 (Block, L, Col_Object_Detail_Label_Length, Row, Rows (Row).Label_Length);
         Put_U32 (Block, L, Col_Object_Detail_Label_At, Row, Rows (Row).Label_At);
         Put_U32 (Block, L, Col_Object_Detail_Label_Len, Row, Rows (Row).Label_Len);
         Put_U32 (Block, L, Col_Object_Detail_Help_Text_At, Row, Rows (Row).Help_Text_At);
         Put_U32 (Block, L, Col_Object_Detail_Help_Text_Len, Row, Rows (Row).Help_Text_Len);
         Put_U32 (Block, L, Col_Object_Detail_Display_Format_At, Row, Rows (Row).Display_Format_At);
         Put_U32 (Block, L, Col_Object_Detail_Display_Format_Len, Row, Rows (Row).Display_Format_Len);
         Put_U32 (Block, L, Col_Object_Detail_Label_Mode_Word, Row, Rows (Row).Label_Mode_Word);
         Put_U32 (Block, L, Col_Object_Detail_Array_Index, Row, Rows (Row).Array_Index);
         Put_U32 (Block, L, Col_Object_Detail_Text_Runs_First, Row, Rows (Row).Text_Runs_First);
         Put_U32 (Block, L, Col_Object_Detail_Text_Runs_Count, Row, Rows (Row).Text_Runs_Count);
         Put_U32 (Block, L, Col_Object_Detail_Items_First, Row, Rows (Row).Items_First);
         Put_U32 (Block, L, Col_Object_Detail_Items_Count, Row, Rows (Row).Items_Count);
         Put_U32 (Block, L, Col_Object_Detail_Term_Bmp, Row, Rows (Row).Term_Bmp);
         Put_U32 (Block, L, Col_Object_Detail_Con_Num, Row, Rows (Row).Con_Num);
      end loop;
   end Write_Details;

   procedure Write_Refs (Block : in out Bytes; L : Layout; Rows : Heap.Ref_Table) with
     Pre =>
       Sealable (L, Block)
       and then (for all C in Col_Ref_Owner .. Col_Ref_Target => L.Lengths (C) = Rows'Length)
   is
   begin
      for Row in Rows'Range loop
         Put_U32 (Block, L, Col_Ref_Owner, Row, Rows (Row).Owner);
         Put_U16 (Block, L, Col_Ref_Kind, Row, Rows (Row).Kind);
         Put_U32 (Block, L, Col_Ref_Target, Row, Rows (Row).Target);
      end loop;
   end Write_Refs;

   procedure Write_Text_Runs (Block : in out Bytes; L : Layout; Rows : Heap.Text_Run_Table) with
     Pre =>
       Sealable (L, Block)
       and then (for all C in Col_Text_Run_Start .. Col_Text_Run_Font_Id => L.Lengths (C) = Rows'Length)
   is
   begin
      for Row in Rows'Range loop
         Put_U32 (Block, L, Col_Text_Run_Start, Row, Rows (Row).Start);
         Put_U32 (Block, L, Col_Text_Run_Font_Id, Row, Rows (Row).Font_Id);
      end loop;
   end Write_Text_Runs;

   procedure Write_Items (Block : in out Bytes; L : Layout; Rows : Heap.Item_Table) with
     Pre =>
       Sealable (L, Block)
       and then (for all C in Col_Item_Text_At .. Col_Item_Text_Len => L.Lengths (C) = Rows'Length)
   is
   begin
      for Row in Rows'Range loop
         Put_U32 (Block, L, Col_Item_Text_At, Row, Rows (Row).Text_At);
         Put_U32 (Block, L, Col_Item_Text_Len, Row, Rows (Row).Text_Len);
      end loop;
   end Write_Items;

   procedure Write_Selector_Ranges (Block : in out Bytes; L : Layout; Rows : Heap.Selector_Range_Table) with
     Pre =>
       Sealable (L, Block)
       and then (for all C in Col_Selector_Range_Low .. Col_Selector_Range_Frame => L.Lengths (C) = Rows'Length)
   is
   begin
      for Row in Rows'Range loop
         Put_U32 (Block, L, Col_Selector_Range_Low, Row, Records.To_U32 (Rows (Row).Low));
         Put_U32 (Block, L, Col_Selector_Range_High, Row, Records.To_U32 (Rows (Row).High));
         Put_U32 (Block, L, Col_Selector_Range_Low_Bound, Row, Rows (Row).Low_Bound);
         Put_U32 (Block, L, Col_Selector_Range_High_Bound, Row, Rows (Row).High_Bound);
         Put_U32 (Block, L, Col_Selector_Range_Frame, Row, Rows (Row).Frame);
      end loop;
   end Write_Selector_Ranges;

   procedure Write_Selector_Strings (Block : in out Bytes; L : Layout; Rows : Heap.Selector_String_Table) with
     Pre =>
       Sealable (L, Block)
       and then
         (for all C in Col_Selector_String_Text_At .. Col_Selector_String_Text_Len => L.Lengths (C) = Rows'Length)
   is
   begin
      for Row in Rows'Range loop
         Put_U32 (Block, L, Col_Selector_String_Text_At, Row, Rows (Row).Text_At);
         Put_U32 (Block, L, Col_Selector_String_Text_Len, Row, Rows (Row).Text_Len);
      end loop;
   end Write_Selector_Strings;

   procedure Write_Plot_Names (Block : in out Bytes; L : Layout; Rows : Heap.Plot_Name_Table) with
     Pre =>
       Sealable (L, Block)
       and then (for all C in Col_Plot_Name_Owner .. Col_Plot_Name_Text_Len => L.Lengths (C) = Rows'Length)
   is
   begin
      for Row in Rows'Range loop
         Put_U32 (Block, L, Col_Plot_Name_Owner, Row, Rows (Row).Owner);
         Put_U32 (Block, L, Col_Plot_Name_Text_At, Row, Rows (Row).Text_At);
         Put_U32 (Block, L, Col_Plot_Name_Text_Len, Row, Rows (Row).Text_Len);
      end loop;
   end Write_Plot_Names;

   procedure Write_Plot_Colors (Block : in out Bytes; L : Layout; Rows : Heap.Plot_Color_Table) with
     Pre =>
       Sealable (L, Block)
       and then (for all C in Col_Plot_Color_Owner .. Col_Plot_Color_Rgb => L.Lengths (C) = Rows'Length)
   is
   begin
      for Row in Rows'Range loop
         Put_U32 (Block, L, Col_Plot_Color_Owner, Row, Rows (Row).Owner);
         Put_U32 (Block, L, Col_Plot_Color_Rgb, Row, Rows (Row).Rgb);
      end loop;
   end Write_Plot_Colors;

   procedure Write_Constants (Block : in out Bytes; L : Layout; Rows : Heap.Constant_Table) with
     Pre =>
       Sealable (L, Block)
       and then (for all C in Col_Bd_Constant_Present .. Col_Bd_Constant_Text_Len => L.Lengths (C) = Rows'Length)
   is
   begin
      for Row in Rows'Range loop
         Put_U8 (Block, L, Col_Bd_Constant_Present, Row, Rows (Row).Present);
         Put_U32 (Block, L, Col_Bd_Constant_Raw_At, Row, Rows (Row).Raw_At);
         Put_U32 (Block, L, Col_Bd_Constant_Raw_Len, Row, Rows (Row).Raw_Len);
         Put_U8 (Block, L, Col_Bd_Constant_Scalar, Row, Rows (Row).Scalar);
         Put_U32 (Block, L, Col_Bd_Constant_Text_At, Row, Rows (Row).Text_At);
         Put_U32 (Block, L, Col_Bd_Constant_Text_Len, Row, Rows (Row).Text_Len);
      end loop;
   end Write_Constants;

   procedure Write_Frame_Rows (Block : in out Bytes; L : Layout; Rows : Heap.Frames_Table) with
     Pre =>
       Sealable (L, Block)
       and then
         (for all C in Col_Bd_Frames_Present .. Col_Bd_Frames_Selector_Strings_Count => L.Lengths (C) = Rows'Length)
   is
   begin
      for Row in Rows'Range loop
         Put_U8 (Block, L, Col_Bd_Frames_Present, Row, Rows (Row).Present);
         Put_U32 (Block, L, Col_Bd_Frames_D_Idx, Row, Rows (Row).D_Idx);
         Put_U32 (Block, L, Col_Bd_Frames_Default_Frame, Row, Rows (Row).Default_Frame);
         Put_U32 (Block, L, Col_Bd_Frames_Selector_Ranges_First, Row, Rows (Row).Selector_Ranges_First);
         Put_U32 (Block, L, Col_Bd_Frames_Selector_Ranges_Count, Row, Rows (Row).Selector_Ranges_Count);
         Put_U32 (Block, L, Col_Bd_Frames_Selector_Strings_First, Row, Rows (Row).Selector_Strings_First);
         Put_U32 (Block, L, Col_Bd_Frames_Selector_Strings_Count, Row, Rows (Row).Selector_Strings_Count);
      end loop;
   end Write_Frame_Rows;

   procedure Write_Signals (Block : in out Bytes; L : Layout; Rows : Heap.Signal_Table) with
     Pre =>
       Sealable (L, Block)
       and then (for all C in Col_Bd_Signal_Present .. Col_Bd_Signal_Last_Signal_Kind => L.Lengths (C) = Rows'Length)
   is
   begin
      for Row in Rows'Range loop
         Put_U8 (Block, L, Col_Bd_Signal_Present, Row, Rows (Row).Present);
         Put_U32 (Block, L, Col_Bd_Signal_Wire_Table_At, Row, Rows (Row).Wire_Table_At);
         Put_U32 (Block, L, Col_Bd_Signal_Wire_Table_Len, Row, Rows (Row).Wire_Table_Len);
         Put_U16 (Block, L, Col_Bd_Signal_Last_Signal_Kind, Row, Rows (Row).Last_Signal_Kind);
      end loop;
   end Write_Signals;

   procedure Write_Primitives (Block : in out Bytes; L : Layout; Rows : Heap.Primitive_Table) with
     Pre =>
       Sealable (L, Block)
       and then (for all C in Col_Bd_Primitive_Present .. Col_Bd_Primitive_Prim_Res_Id => L.Lengths (C) = Rows'Length)
   is
   begin
      for Row in Rows'Range loop
         Put_U8 (Block, L, Col_Bd_Primitive_Present, Row, Rows (Row).Present);
         Put_U16 (Block, L, Col_Bd_Primitive_Prim_Res_Id, Row, Rows (Row).Prim_Res_Id);
      end loop;
   end Write_Primitives;

   procedure Write_Calls (Block : in out Bytes; L : Layout; Rows : Heap.Foreign_Call_Table) with
     Pre =>
       Sealable (L, Block)
       and then
         (for all C in Col_Bd_Foreign_Call_Present .. Col_Bd_Foreign_Call_Entry_Point_Len =>
            L.Lengths (C) = Rows'Length)
   is
   begin
      for Row in Rows'Range loop
         Put_U8 (Block, L, Col_Bd_Foreign_Call_Present, Row, Rows (Row).Present);
         Put_U32 (Block, L, Col_Bd_Foreign_Call_Library_Path_At, Row, Rows (Row).Library_Path_At);
         Put_U32 (Block, L, Col_Bd_Foreign_Call_Library_Path_Len, Row, Rows (Row).Library_Path_Len);
         Put_U32 (Block, L, Col_Bd_Foreign_Call_Entry_Point_At, Row, Rows (Row).Entry_Point_At);
         Put_U32 (Block, L, Col_Bd_Foreign_Call_Entry_Point_Len, Row, Rows (Row).Entry_Point_Len);
      end loop;
   end Write_Calls;

   procedure Write_Numerics (Block : in out Bytes; L : Layout; Rows : Heap.Numeric_Range_Table) with
     Pre =>
       Sealable (L, Block)
       and then (for all C in Col_Fp_Numeric_Range_Present .. Col_Fp_Numeric_Range_Max => L.Lengths (C) = Rows'Length)
   is
   begin
      for Row in Rows'Range loop
         Put_U8 (Block, L, Col_Fp_Numeric_Range_Present, Row, Rows (Row).Present);
         Put_U64 (Block, L, Col_Fp_Numeric_Range_Min, Row, Rows (Row).Min_Bits);
         Put_U64 (Block, L, Col_Fp_Numeric_Range_Max, Row, Rows (Row).Max_Bits);
      end loop;
   end Write_Numerics;

   procedure Write_Graphs (Block : in out Bytes; L : Layout; Rows : Heap.Graph_Table) with
     Pre =>
       Sealable (L, Block)
       and then
         (for all C in Col_Fp_Graph_Plot_Names_First .. Col_Fp_Graph_Plot_Colors_Count => L.Lengths (C) = Rows'Length)
   is
   begin
      for Row in Rows'Range loop
         Put_U32 (Block, L, Col_Fp_Graph_Plot_Names_First, Row, Rows (Row).Plot_Names_First);
         Put_U32 (Block, L, Col_Fp_Graph_Plot_Names_Count, Row, Rows (Row).Plot_Names_Count);
         Put_U32 (Block, L, Col_Fp_Graph_Plot_Colors_First, Row, Rows (Row).Plot_Colors_First);
         Put_U32 (Block, L, Col_Fp_Graph_Plot_Colors_Count, Row, Rows (Row).Plot_Colors_Count);
      end loop;
   end Write_Graphs;

   procedure Seal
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
      Sealed           : out Boolean)
   is
      L    : Layout;
      Fits : Boolean;
   begin
      Sealed := False;
      if Inflated_Length > Inflated'Length then
         return;
      end if;
      Compute
        ([Container_Table        => (if Has_Container then 1 else 0),
          Block_Table            => (if Has_Container then H.Block_Count else 0),
          Section_Table          => Rows'Length,
          Heap_Table             => Heaps'Length,
          Object_Table           => Objects'Length,
          Object_Bounds_Table    => Bounds'Length,
          Object_Color_Table     => Colors'Length,
          Object_Detail_Table    => Details'Length,
          Ref_Table              => Refs'Length,
          Text_Run_Table         => Text_Runs'Length,
          Item_Table             => Items'Length,
          Selector_Range_Table   => Selector_Ranges'Length,
          Selector_String_Table  => Selector_Strings'Length,
          Plot_Name_Table        => Plot_Names'Length,
          Plot_Color_Table       => Plot_Colors'Length,
          Bd_Constant_Table      => Constants'Length,
          Bd_Frames_Table        => Frame_Rows'Length,
          Bd_Signal_Table        => Signals'Length,
          Bd_Primitive_Table     => Primitives'Length,
          Bd_Foreign_Call_Table  => Calls'Length,
          Fp_Numeric_Range_Table => Numerics'Length,
          Fp_Graph_Table         => Graphs'Length],
         File'Length,
         Inflated_Length,
         Strings'Length,
         L,
         Fits);
      if not Fits or else L.Size /= Block'Length then
         return;
      end if;
      Write_Header (Block, L);
      Zero_Gaps (Block, L);
      if Has_Container then
         Write_Container (Block, L, File, H, Container.Own_Rows (Rows));
         Write_Blocks (Block, L, File, H);
      end if;
      Write_Sections (Block, L, Rows);
      Write_Heaps (Block, L, Heaps);
      Write_Objects (Block, L, Objects);
      Write_Bounds (Block, L, Bounds);
      Write_Colors (Block, L, Colors);
      Write_Details (Block, L, Details);
      Write_Refs (Block, L, Refs);
      Write_Text_Runs (Block, L, Text_Runs);
      Write_Items (Block, L, Items);
      Write_Selector_Ranges (Block, L, Selector_Ranges);
      Write_Selector_Strings (Block, L, Selector_Strings);
      Write_Plot_Names (Block, L, Plot_Names);
      Write_Plot_Colors (Block, L, Plot_Colors);
      Write_Constants (Block, L, Constants);
      Write_Frame_Rows (Block, L, Frame_Rows);
      Write_Signals (Block, L, Signals);
      Write_Primitives (Block, L, Primitives);
      Write_Calls (Block, L, Calls);
      Write_Numerics (Block, L, Numerics);
      Write_Graphs (Block, L, Graphs);
      Recall_Placed (L, Col_Arena_File);
      Copy (File, 0, Block, L.Offsets (Col_Arena_File), File'Length);
      Recall_Placed (L, Col_Arena_Inflated);
      Copy (Inflated, 0, Block, L.Offsets (Col_Arena_Inflated), Inflated_Length);
      Recall_Placed (L, Col_Arena_Strings);
      Copy (Strings, 0, Block, L.Offsets (Col_Arena_Strings), Strings'Length);
      Sealed := True;
   end Seal;

   function Header_Word (Doc : Bytes; Base : Offset; Column : Column_Id) return U64 is
     (Host_U64 (Doc, Base + U64_Size * Column_Id'Pos (Column)))
   with Pre => Doc'Length >= Header_Bytes and then Base in Column_Offsets_At | Column_Lengths_At;

   procedure Open (Doc : Bytes; V : out View; Valid : out Boolean) is
      Length         : constant Offset := Doc'Length;
      File_At        : U64;
      File_Length    : U64;
      Own_At         : U64;
      Sec_Rels_At    : U64;
      Sec_Rels_Count : U64;
      Own            : Offset;
   begin
      V := (others => 0);
      Valid := False;
      if Length < Header_Bytes then
         return;
      end if;
      File_At := Header_Word (Doc, Column_Offsets_At, Col_Arena_File);
      File_Length := Header_Word (Doc, Column_Lengths_At, Col_Arena_File);
      Own_At := Header_Word (Doc, Column_Offsets_At, Col_Container_Own_Sections);
      Sec_Rels_At := Header_Word (Doc, Column_Offsets_At, Col_Section_Sec_Rel);
      Sec_Rels_Count := Header_Word (Doc, Column_Lengths_At, Col_Section_Sec_Rel);
      if Header_Word (Doc, Column_Lengths_At, Col_Container_Own_Sections) = 0
        or else File_Length > Max_File_Bytes
        or else File_At > U64 (Length)
        or else File_Length > U64 (Length) - File_At
        or else Own_At > U64 (Length - U32_Size)
        or else Sec_Rels_At > U64 (Length)
        or else Sec_Rels_At mod U32_Size /= 0
        or else Sec_Rels_Count > (U64 (Length) - Sec_Rels_At) / U32_Size
      then
         return;
      end if;
      Own := Offset (Host_U32 (Doc, Offset (Own_At)));
      if U64 (Own) > Sec_Rels_Count then
         return;
      end if;
      V :=
        (File_At     => Offset (File_At),
         File_Length => Offset (File_Length),
         Sec_Rels_At => Offset (Sec_Rels_At),
         Own         => Own);
      Valid := True;
   end Open;

   procedure Other_Row_Kept
     (Before : Bytes; After : Bytes; L : Layout; Column : Column_Id; Row : Offset; Other : Offset)
   is
      At_Row   : constant Offset := L.Offsets (Column) + U32_Size * Row;
      At_Other : constant Offset := L.Offsets (Column) + U32_Size * Other;
   begin
      Recall_Placed (L, Column);
      pragma Assert (At_Other + U32_Size <= At_Row or else At_Row + U32_Size <= At_Other);
      pragma Assert (Same_Bytes (Before, At_Other, After, At_Other, U32_Size));
      Same_Bytes_Same_Host_U32 (Before, At_Other, After, At_Other);
   end Other_Row_Kept;

end Lw.Document;
