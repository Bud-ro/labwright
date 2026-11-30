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
     Pre => Sealable (L, Block) and then Column_Scalar (Column) = Scalar_U8 and then Row < L.Lengths (Column)
   is
   begin
      Recall_Placed (L, Column);
      Block (L.Offsets (Column) + Row) := Value;
   end Put_U8;

   procedure Put_U16 (Block : in out Bytes; L : Layout; Column : Column_Id; Row : Offset; Value : U16) with
     Pre => Sealable (L, Block) and then Column_Scalar (Column) = Scalar_U16 and then Row < L.Lengths (Column)
   is
   begin
      Recall_Placed (L, Column);
      Put_Host_U16 (Block, L.Offsets (Column) + U16_Size * Row, Value);
   end Put_U16;

   procedure Put_U32 (Block : in out Bytes; L : Layout; Column : Column_Id; Row : Offset; Value : U32) with
     Pre => Sealable (L, Block) and then Column_Scalar (Column) = Scalar_U32 and then Row < L.Lengths (Column)
   is
   begin
      Recall_Placed (L, Column);
      Put_Host_U32 (Block, L.Offsets (Column) + U32_Size * Row, Value);
   end Put_U32;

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

   function Own_Rows (Rows : Container.Section_Table) return Offset with
     Post => Own_Rows'Result <= Rows'Length
   is
      Own : Offset := 0;
   begin
      for Row in Rows'Range loop
         pragma Loop_Invariant (Own <= Row);
         if Rows (Row).Space = Section_Space'Pos (Tables.Own) then
            Own := Own + 1;
         end if;
      end loop;
      return Own;
   end Own_Rows;

   procedure Seal
     (File            : Bytes;
      H               : Container.Header;
      Has_Container   : Boolean;
      Rows            : Container.Section_Table;
      Inflated        : Bytes;
      Inflated_Length : Offset;
      Block           : in out Bytes;
      Sealed          : out Boolean)
   is
      L    : Layout;
      Fits : Boolean;
   begin
      Sealed := False;
      if Inflated_Length > Inflated'Length then
         return;
      end if;
      Compute
        ((if Has_Container then Parsed_Counts (H.Block_Count, Rows'Length) else Loose_Counts (Rows'Length)),
         File'Length,
         Inflated_Length,
         0,
         L,
         Fits);
      if not Fits or else L.Size /= Block'Length then
         return;
      end if;
      Write_Header (Block, L);
      Zero_Gaps (Block, L);
      if Has_Container then
         Write_Container (Block, L, File, H, Own_Rows (Rows));
         Write_Blocks (Block, L, File, H);
      end if;
      Write_Sections (Block, L, Rows);
      Recall_Placed (L, Col_Arena_File);
      Copy (File, 0, Block, L.Offsets (Col_Arena_File), File'Length);
      Recall_Placed (L, Col_Arena_Inflated);
      Copy (Inflated, 0, Block, L.Offsets (Col_Arena_Inflated), Inflated_Length);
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

end Lw.Document;
