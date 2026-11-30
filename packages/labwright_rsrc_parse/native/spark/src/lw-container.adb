with Lw.Envelope;

package body Lw.Container is

   use Lw.Octets;
   use Lw.Tables;

   Magic : constant array (Offset range 0 .. Magic_Length - 1) of U8 :=
     [Character'Pos ('R'), Character'Pos ('S'), Character'Pos ('R'), Character'Pos ('C'), 16#0d#, 16#0a#];

   function Has_Magic (File : Bytes; At_Offset : Offset) return Boolean is
     (for all I in Magic'Range => File (At_Offset + I) = Magic (I));

   procedure Read_Header (File : Bytes; H : out Header; Result : out Tables.Status; Detail : out U64) is
      Length    : constant Offset := File'Length;
      Count_Pos : Offset;
   begin
      H := (others => 0);
      Detail := 0;
      if Length > Max_File_Bytes then
         Result := Too_Large;
         return;
      end if;
      if Length < Header_Size then
         Result := Too_Small;
         return;
      end if;
      if not Has_Magic (File, 0) then
         Result := Bad_Magic;
         return;
      end if;
      H.Info_Offset := Word (File, Info_Offset_At);
      H.Data_Offset := Word (File, Data_Offset_At);
      H.Data_Size := Word (File, Data_Size_At);
      if H.Info_Offset > Length - Vi_Name_Offset_At then
         Detail := U64 (H.Info_Offset);
         Result := Info_Offset_Out_Of_Range;
         return;
      end if;
      Count_Pos := H.Info_Offset + Word (File, H.Info_Offset + Block_List_Rel_At);
      if Count_Pos > Length - Word_Size then
         Detail := U64 (Count_Pos);
         Result := Truncated_Word;
         return;
      end if;
      H.Count := Word (File, Count_Pos);
      if H.Count > Max_Block_Count then
         Detail := U64 (H.Count);
         Result := Implausible_Block_Count;
         return;
      end if;
      H.Entries := Count_Pos + Word_Size;
      H.Block_Count := Offset'Min (H.Count + 1, (Length - H.Entries) / Block_Entry_Size);
      H.Desc_Base := Count_Pos + Descriptors_After_Block_List;
      Result := Ok;
   end Read_Header;

   function Space_Word (Space : Section_Space) return U32 is
     (case Space is
        when Own => Own_Space_Word,
        when Embedded => Embedded_Space_Word);

   Empty_Section : constant Section_Row :=
     (Tag        => 0,
      Index      => 0,
      Sec_Rel    => 0,
      Stored_At  => 0,
      Stored_Len => 0,
      Body_At    => 0,
      Body_Len   => 0,
      Space      => 0,
      Compressed => 0);

   type Section_Cursor is record
      Space   : Section_Space;
      Block   : Offset;
      Index   : Offset;
      Reads   : Offset;
      Yielded : Offset;
   end record;

   First_Section : constant Section_Cursor := (Space => Own, Block => 0, Index => 0, Reads => 0, Yielded => 0);

   function Valid_Cursor (File : Bytes; H : Header; Cursor : Section_Cursor) return Boolean is
     (Cursor.Block <= H.Block_Count
      and then Cursor.Index <= U32_Last + 1
      and then Cursor.Reads <= Max_Descriptor_Reads (File)
      and then Cursor.Yielded <= (if Cursor.Space = Own then 0 else Max_Descriptor_Reads (File)) + Cursor.Reads)
   with Pre => Valid_Header (File, H);

   function Follows (Next : Section_Cursor; Previous : Section_Cursor) return Boolean is
     (Next.Space > Previous.Space
      or else
        (Next.Space = Previous.Space
         and then
           (Next.Block > Previous.Block or else (Next.Block = Previous.Block and then Next.Index > Previous.Index))));

   procedure Next_Section
     (File   : Bytes;
      H      : Header;
      Cursor : in out Section_Cursor;
      Row    : out Section_Row;
      Found  : out Boolean;
      Result : out Tables.Status;
      Detail : out U64)
   with
     Pre  => Valid_Header (File, H) and then Valid_Cursor (File, H, Cursor),
     Post =>
       Valid_Cursor (File, H, Cursor)
       and then
         (if Found
          then
            Result = Ok
            and then Stored_In_File (Row, File'Length)
            and then Cursor.Yielded = Cursor.Yielded'Old + 1
            and then Follows (Cursor, Cursor'Old)
          else Cursor.Yielded = Cursor.Yielded'Old)
   is
      Length         : constant Offset := File'Length;
      Max_Reads      : constant Offset := Max_Descriptor_Reads (File);
      Entry_At       : Offset;
      Final_Entry    : Boolean;
      Skip           : Boolean;
      Descriptor_End : Offset;
      Descriptor_At  : Offset := 0;
      Index          : Offset;
      Sec_Rel        : U32;
      Stored_At      : Offset;
      Stored         : Offset;
   begin
      Row := Empty_Section;
      Found := False;
      Result := Ok;
      Detail := 0;
      loop
         pragma Loop_Invariant (Valid_Cursor (File, H, Cursor));
         pragma Loop_Invariant (Cursor.Yielded = Cursor.Yielded'Loop_Entry);
         pragma Loop_Invariant (Cursor = Cursor'Loop_Entry or else Follows (Cursor, Cursor'Loop_Entry));
         pragma Loop_Variant
           (Increases => Section_Space'Pos (Cursor.Space), Increases => Cursor.Block, Increases => Cursor.Index);
         if Cursor.Block = H.Block_Count then
            exit when Cursor.Space = Embedded;
            Cursor := (Space => Embedded, Block => 0, Index => 0, Reads => 0, Yielded => Cursor.Yielded);
         else
            Final_Entry := Cursor.Block = H.Count;
            Entry_At := H.Entries + Cursor.Block * Block_Entry_Size;
            Skip :=
              (Final_Entry and then Cursor.Space /= Own)
              or else not All_Printable (File, Entry_At + Block_Tag_At, Word_Size);
            if not Skip then
               Descriptor_End := (if Final_Entry then Name_Table_Header_Size else Descriptor_Size);
               Descriptor_At :=
                 H.Desc_Base + Word (File, Entry_At + Block_Desc_Rel_At) + Cursor.Index * Descriptor_Size;
               Skip :=
                 Cursor.Index > Word (File, Entry_At + Block_Section_Count_Minus1_At)
                 or else Descriptor_At > Length - Descriptor_End;
            end if;
            if Skip then
               Cursor.Block := Cursor.Block + 1;
               Cursor.Index := 0;
            else
               if Cursor.Reads = Max_Reads then
                  Detail := U64 (Cursor.Reads + 1);
                  Result := Too_Many_Descriptors;
                  return;
               end if;
               Cursor.Reads := Cursor.Reads + 1;
               Index := Cursor.Index;
               Cursor.Index := Cursor.Index + 1;
               if Final_Entry or else Be32 (File, Descriptor_At + Descriptor_Space_At) = Space_Word (Cursor.Space)
               then
                  Sec_Rel := Be32 (File, Descriptor_At + Descriptor_Sec_Rel_At);
                  Stored_At := H.Data_Offset + Offset (Sec_Rel);
                  if Stored_At <= Length - Word_Size then
                     Stored := Word (File, Stored_At);
                     Stored_At := Stored_At + Word_Size;
                     if Stored <= H.Data_Size and then Stored <= Length - Stored_At then
                        Row :=
                          (Tag        => Be32 (File, Entry_At + Block_Tag_At),
                           Index      => U32 (Index),
                           Sec_Rel    => Sec_Rel,
                           Stored_At  => U32 (Stored_At),
                           Stored_Len => U32 (Stored),
                           Body_At    => U32 (Stored_At),
                           Body_Len   => U32 (Stored),
                           Space      => Section_Space'Pos (Cursor.Space),
                           Compressed => 0);
                        Cursor.Yielded := Cursor.Yielded + 1;
                        Found := True;
                        return;
                     end if;
                  end if;
               end if;
            end if;
         end if;
      end loop;
   end Next_Section;

   procedure Count_Sections
     (File : Bytes; H : Header; Count : out Offset; Declared : out Offset; Result : out Tables.Status; Detail : out U64)
   is
      Cursor   : Section_Cursor := First_Section;
      Row      : Section_Row;
      Found    : Boolean;
      Envelope : Optional_Offset;
   begin
      Declared := 0;
      loop
         pragma Loop_Invariant (Valid_Cursor (File, H, Cursor) and then Declared <= Max_Inflated_Bytes);
         pragma Loop_Variant
           (Increases => Section_Space'Pos (Cursor.Space), Increases => Cursor.Block, Increases => Cursor.Index);
         Next_Section (File, H, Cursor, Row, Found, Result, Detail);
         exit when not Found;
         Envelope := Lw.Envelope.Declared_Length (File, Offset (Row.Stored_At), Offset (Row.Stored_Len));
         if Envelope /= None then
            Declared := Declared + Offset'Min (Envelope, Max_Inflated_Bytes - Declared);
         end if;
      end loop;
      Count := Cursor.Yielded;
   end Count_Sections;

   procedure Store (Rows : in out Section_Table; At_Row : Offset; File_Length : Offset; Row : Section_Row) with
     Pre  => Rows_Stored (Rows, At_Row, File_Length) and then Stored_In_File (Row, File_Length) and then At_Row < Max_Offset,
     Post => Rows_Stored (Rows, At_Row + 1, File_Length)
   is
   begin
      if At_Row < Rows'Length then
         Rows (At_Row) := Row;
      end if;
   end Store;

   procedure Read_Sections
     (File   : Bytes;
      H      : Header;
      Rows   : in out Section_Table;
      Count  : out Offset;
      Result : out Tables.Status;
      Detail : out U64)
   is
      Cursor : Section_Cursor := First_Section;
      Row    : Section_Row;
      Found  : Boolean;
   begin
      loop
         pragma Loop_Invariant (Valid_Cursor (File, H, Cursor));
         pragma Loop_Invariant (Rows_Stored (Rows, Cursor.Yielded, File'Length));
         pragma Loop_Variant
           (Increases => Section_Space'Pos (Cursor.Space), Increases => Cursor.Block, Increases => Cursor.Index);
         Next_Section (File, H, Cursor, Row, Found, Result, Detail);
         exit when not Found;
         Store (Rows, Cursor.Yielded - 1, File'Length, Row);
      end loop;
      Count := Cursor.Yielded;
   end Read_Sections;

   function Own_Rows (Rows : Section_Table) return Offset is
      Own_Count : Offset := 0;
   begin
      for Row in Rows'Range loop
         pragma Loop_Invariant (Own_Count <= Row);
         if Rows (Row).Space = Section_Space'Pos (Own) then
            Own_Count := Own_Count + 1;
         end if;
      end loop;
      return Own_Count;
   end Own_Rows;

   procedure Vi_Name (File : Bytes; Info_Offset : Offset; Name_At : out Offset; Name_Length : out Offset) is
      Length   : constant Offset := File'Length;
      Rel      : Offset;
      Start    : Offset;
      Size     : Offset;
      Trailing : Optional_Offset;
   begin
      if Info_Offset <= Length - Min_Name_Offset then
         Rel := Word (File, Info_Offset + Vi_Name_Offset_At);
         Start := Info_Offset + Rel;
         if Rel >= Min_Name_Offset and then Start < Length then
            Size := Offset (File (Start));
            if Size > 0 and then Size <= Length - 1 - Start and then All_Printable (File, Start + 1, Size) then
               Name_At := Start + 1;
               Name_Length := Size;
               return;
            end if;
         end if;
      end if;
      Trailing := Trailing_Pascal_Start (File, 0, Length);
      if Trailing = None then
         Name_At := 0;
         Name_Length := 0;
      else
         Name_At := Trailing + 1;
         Name_Length := Offset (File (Trailing));
      end if;
   end Vi_Name;

   procedure Read_Info_Layout (File : Bytes; L : out Info_Layout; Result : out Tables.Status; Detail : out U64) is
      Length        : constant Offset := File'Length;
      Info_At       : Offset;
      Info_Length   : Offset;
      Data_Offset   : Offset;
      Rel           : Offset;
      Block_Count   : Offset;
      Entries       : Offset;
      Final_At      : Offset;
      Has_Final     : Boolean;
      Pre_Gap_At    : Offset;
      Desc_Base     : Offset;
      Max_Records   : Offset;
      Run_Start     : Offset;
      Run_End       : Offset := 0;
      Clean         : Boolean := True;
      Reads         : Offset := 0;
      Block         : Offset := 0;
      Entry_At      : Offset;
      Section_Count : Offset;
      First         : Offset;
      Index         : Offset;
      Descriptor_At : Offset;
      Name_Table_At : Offset;
      Name_At       : Offset;
      Name_End      : Offset;
      Named         : Boolean := False;
      Declared_At   : Offset;
      Size          : Offset;
      Trailing      : Optional_Offset;
   begin
      L := (Has_Final_Entry => False, others => 0);
      Detail := 0;
      if Length > Max_File_Bytes then
         Result := Too_Large;
         return;
      end if;
      if Length < Header_Size then
         Result := Too_Small;
         return;
      end if;
      if not Has_Magic (File, 0) then
         Result := Bad_Magic;
         return;
      end if;
      Info_At := Word (File, Info_Offset_At);
      Data_Offset := Word (File, Data_Offset_At);
      if Data_Offset < Header_Size or else Data_Offset > Info_At or else Info_At > Length then
         Result := Region_Order;
         return;
      end if;
      Info_Length := Length - Info_At;
      if Info_Length < Vi_Name_Offset_At then
         Result := Info_Too_Small;
         return;
      end if;
      Rel := Word (File, Info_At + Block_List_Rel_At);
      if Rel < Vi_Name_Offset_At or else Rel > Info_Length then
         Detail := U64 (Rel);
         Result := Implausible_Block_List_Rel;
         return;
      end if;
      if not Has_Magic (File, Info_At) then
         Result := Bad_Magic;
         return;
      end if;
      if Rel > Info_Length - Word_Size then
         Result := Block_List_Out_Of_Range;
         return;
      end if;
      Block_Count := Word (File, Info_At + Rel);
      if Block_Count > Max_Block_Count then
         Detail := U64 (Block_Count);
         Result := Implausible_Block_Count;
         return;
      end if;
      Entries := Rel + Word_Size;
      Final_At := Entries + Block_Count * Block_Entry_Size;
      if Final_At > Info_Length then
         Result := Block_Entries_Out_Of_Range;
         return;
      end if;
      Has_Final :=
        Final_At <= Info_Length - Block_Entry_Size and then All_Printable (File, Info_At + Final_At, Word_Size);
      Pre_Gap_At := Final_At + (if Has_Final then Block_Entry_Size else 0);
      Desc_Base := Rel + Descriptors_After_Block_List;
      Max_Records := Info_Length / Descriptor_Size;
      Run_Start := Info_Length;
      while Clean and then Block < Block_Count loop
         pragma Loop_Invariant (Reads <= Max_Records);
         pragma Loop_Invariant (Run_End <= Info_Length and then Run_Start <= Info_Length);
         pragma Loop_Variant (Increases => Block);
         Entry_At := Info_At + Entries + Block * Block_Entry_Size;
         Section_Count := Word (File, Entry_At + Block_Section_Count_Minus1_At) + 1;
         First := Desc_Base + Word (File, Entry_At + Block_Desc_Rel_At);
         Index := 0;
         while Index < Section_Count loop
            pragma Loop_Invariant (Reads <= Max_Records);
            pragma Loop_Invariant (Run_End <= Info_Length and then Run_Start <= Info_Length);
            pragma Loop_Variant (Increases => Index);
            Descriptor_At := First + Index * Descriptor_Size;
            if Descriptor_At > Info_Length - Descriptor_Size or else Reads = Max_Records then
               Clean := False;
               exit;
            end if;
            Reads := Reads + 1;
            Run_Start := Offset'Min (Run_Start, Descriptor_At);
            Run_End := Offset'Max (Run_End, Descriptor_At + Descriptor_Size);
            Index := Index + 1;
         end loop;
         Block := Block + 1;
      end loop;
      Clean :=
        Clean
        and then Run_End > Run_Start
        and then Run_Start = Pre_Gap_At + Pre_Gap_Size
        and then (Run_End - Run_Start) mod Descriptor_Size = 0;
      Name_Table_At := (if Clean then Run_End else Pre_Gap_At);
      Name_At := Info_Length;
      Name_End := Info_Length;
      if Clean and then Rel = Min_Name_Offset then
         Declared_At := Word (File, Info_At + Vi_Name_Offset_At);
         if Declared_At >= Name_Table_At and then Declared_At < Info_Length then
            Size := Offset (File (Info_At + Declared_At));
            if Size > 0 and then Size <= Info_Length - 1 - Declared_At then
               Name_At := Declared_At;
               Name_End := Declared_At + 1 + Size;
               Named := True;
            end if;
         end if;
      end if;
      if not Named then
         Trailing := Trailing_Pascal_Start (File, Info_At + Name_Table_At, Length);
         if Trailing /= None then
            Name_At := Trailing - Info_At;
         end if;
      end if;
      L :=
        (Info_At          => Info_At,
         Info_Length      => Info_Length,
         Data_Offset      => Data_Offset,
         Block_List_Rel   => Rel,
         Block_Count      => Block_Count,
         Has_Final_Entry  => Has_Final,
         Descriptors_At   => (if Clean then Run_Start else 0),
         Descriptor_Count => (if Clean then (Run_End - Run_Start) / Descriptor_Size else 0),
         Name_Table_At    => Name_Table_At,
         Name_At          => Name_At,
         Name_End         => Name_End);
      Result := Ok;
   end Read_Info_Layout;

   function Name_Table_Sec_Rel (File : Bytes; L : Info_Layout) return Optional_Offset is
     (if L.Name_At - L.Name_Table_At /= Name_Table_Header_Size
      then None
      else Word (File, L.Info_At + L.Name_Table_At + Name_Table_Sec_Rel_At));

   function Final_Entry_Sec_Rel (File : Bytes; L : Info_Layout) return Optional_Offset is
   begin
      if not L.Has_Final_Entry or else L.Descriptor_Count = 0 then
         return None;
      end if;
      if L.Block_List_Rel + Descriptors_After_Block_List
        + Word (File, L.Info_At + Final_Entry_At (L) + Block_Desc_Rel_At)
        /= L.Name_Table_At
      then
         return None;
      end if;
      return Name_Table_Sec_Rel (File, L);
   end Final_Entry_Sec_Rel;

end Lw.Container;
