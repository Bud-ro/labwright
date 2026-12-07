with Lw.Octets; use Lw.Octets;

package body Lw.Container_Write is

   procedure Put_Dev (B : in out Byte_Array; Pos : in out Big; Devs : Deviation_Array; Pool : Byte_Array; V : U32; Ok : in out Boolean)
   is
   begin
      if Big (V) >= Devs'Length then
         Ok := False;
         return;
      end if;
      Put_Bytes (B, Pos, B'Length, Pool, Big (Devs (Big (V)).Content.First), Dev_Len (Devs, V), Ok);
   end Put_Dev;

   procedure Put_Optional
     (B : in out Byte_Array; Pos : in out Big; Devs : Deviation_Array; Pool : Byte_Array; V : U32; Ok : in out Boolean)
   is
   begin
      if V /= None then
         Put_Dev (B, Pos, Devs, Pool, V, Ok);
      else
         Put32 (B, Pos, B'Length, 0, Ok);
      end if;
   end Put_Optional;

   procedure Put_Entry (B : in out Byte_Array; Pos : in out Big; Tag : U32; Count : U32; Rel : U32; Ok : in out Boolean) with
     Pre  => B'First = 0 and then Pos >= 0,
     Post => Wrote (B'Old, B, Ok'Old, Ok, Pos'Old, Pos, Entry_Size)
       and then (if Ok then
                   Word_Bytes (B, Pos'Old + Entry_Tag, Tag) and then Word_Bytes (B, Pos'Old + Entry_Count_Minus1, Count)
                   and then Word_Bytes (B, Pos'Old + Entry_Desc_Rel, Rel))
   is
      Start : constant Big := Pos with Ghost;
   begin
      Put32 (B, Pos, B'Length, Tag, Ok);
      Put32 (B, Pos, B'Length, Count, Ok);
      pragma Assert (if Ok then Word_Bytes (B, Start + Entry_Tag, Tag));
      Put32 (B, Pos, B'Length, Rel, Ok);
   end Put_Entry;

   procedure Put_Descriptor
     (B     : in out Byte_Array;
      Pos   : in out Big;
      Devs  : Deviation_Array;
      Pool  : Byte_Array;
      Id    : U32;
      Name  : U32;
      W8    : U32;
      Rel   : U32;
      W16   : U32;
      Ok    : in out Boolean)
   with
     Pre  => B'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Pos >= 0
       and then (W8 = None or else Dev_Len (Devs, W8) = Word)
       and then (W16 = None or else Dev_Len (Devs, W16) = Word),
     Post => Wrote (B'Old, B, Ok'Old, Ok, Pos'Old, Pos, Descriptor_Size)
       and then (if Ok then
                   Word_Bytes (B, Pos'Old + Descriptor_Id, Id)
                   and then Word_Bytes (B, Pos'Old + Descriptor_Name_Offset, Name)
                   and then Optional_Word (Devs, Pool, W8, B, Pos'Old + Descriptor_Word8_At)
                   and then Word_Bytes (B, Pos'Old + Descriptor_Sec_Rel, Rel)
                   and then Optional_Word (Devs, Pool, W16, B, Pos'Old + Descriptor_Word16_At))
   is
      Start : constant Big := Pos with Ghost;
      Head  : Byte_Array (B'Range) with Ghost;
   begin
      Put32 (B, Pos, B'Length, Id, Ok);
      Put32 (B, Pos, B'Length, Name, Ok);
      Put_Optional (B, Pos, Devs, Pool, W8, Ok);
      if not Ok then
         return;
      end if;
      pragma Assert (Word_Bytes (B, Start + Descriptor_Id, Id));
      Head := B;
      Put32 (B, Pos, B'Length, Rel, Ok);
      Put_Optional (B, Pos, Devs, Pool, W16, Ok);
      if not Ok then
         return;
      end if;
      Kept_Below (Head, B, Start + Descriptor_Sec_Rel, Pos);
      Word_Below (Head, B, Start + Descriptor_Id, Id, Start + Descriptor_Sec_Rel);
      Word_Below (Head, B, Start + Descriptor_Name_Offset, Name, Start + Descriptor_Sec_Rel);
      Descriptor_Below (Devs, Pool, W8, Start + Descriptor_Word8_At, Start + Descriptor_Sec_Rel, Head, B);
   end Put_Descriptor;

   procedure Put_Name (B : in out Byte_Array; Pos : in out Big; Pool : Byte_Array; From : Big; Len : Big; Ok : in out Boolean)
   with
     Pre  => B'First = 0 and then Pool'First = 0 and then Pos >= 0 and then Len in 0 .. Max_Name,
     Post => Wrote (B'Old, B, Ok'Old, Ok, Pos'Old, Pos, 1 + Len)
       and then (if Ok then
                   Fits (B'Length, Pos'Old, 1 + Len) and then B (Pos'Old) = U8 (Len mod U8_Modulus)
                   and then Fits (Pool'Length, From, Len) and then Same (B, Pos'Old + 1, Pool, From, Len))
   is
   begin
      Put (B, Pos, B'Length, U8 (Len mod U8_Modulus), Ok);
      Put_Bytes (B, Pos, B'Length, Pool, From, Len, Ok);
   end Put_Name;

   procedure Write_Head
     (File  : Rows.File_Row;
      Devs  : Deviation_Array;
      Pool  : Byte_Array;
      Files : File_Devs;
      F     : Frame;
      N     : Big;
      B     : in out Byte_Array;
      Pos   : out Big;
      Ok    : out Boolean)
   is
   begin
      Pos := 0;
      Ok := True;
      Put_Bytes (B, Pos, B'Length, Magic, 0, Magic'Length, Ok);
      Put16 (B, Pos, B'Length, File.Format, Ok);
      pragma Assert (if Ok then (for all I in Magic'Range => B (I) = Magic (I)));
      Put32 (B, Pos, B'Length, File.Kind, Ok);
      Put32 (B, Pos, B'Length, File.Creator, Ok);
      pragma Assert
        (if Ok then
           (for all I in Magic'Range => B (I) = Magic (I)) and then Half_Bytes (B, Format_At, File.Format)
           and then Word_Bytes (B, Kind_At, File.Kind) and then Word_Bytes (B, Creator_At, File.Creator));
      Put32 (B, Pos, B'Length, U32 (F.Info), Ok);
      Put32 (B, Pos, B'Length, U32 (Info_Size (F, N)), Ok);
      Put32 (B, Pos, B'Length, Data_Offset, Ok);
      pragma Assert
        (if Ok then
           Pos = Data_Size_At
           and then (for all I in Magic'Range => B (I) = Magic (I)) and then Half_Bytes (B, Format_At, File.Format)
           and then Word_Bytes (B, Kind_At, File.Kind) and then Word_Bytes (B, Creator_At, File.Creator)
           and then Word_Bytes (B, Info_Offset_At, U32 (F.Info))
           and then Word_Bytes (B, Info_Size_At, U32 (Info_Size (F, N)))
           and then Word_Bytes (B, Data_Offset_At, Data_Offset));
      if Files (Data_Size) /= None then
         pragma Assert (Dev_Len (Devs, Files (Data_Size)) = Word);
         Put_Dev (B, Pos, Devs, Pool, Files (Data_Size), Ok);
      else
         Put32 (B, Pos, B'Length, U32 (F.Info - Data_Offset), Ok);
      end if;
      pragma Assert
        (if Ok then
           Pos = Data_Offset
           and then (for all I in Magic'Range => B (I) = Magic (I)) and then Half_Bytes (B, Format_At, File.Format)
           and then Word_Bytes (B, Kind_At, File.Kind) and then Word_Bytes (B, Creator_At, File.Creator)
           and then Word_Bytes (B, Info_Offset_At, U32 (F.Info))
           and then Word_Bytes (B, Info_Size_At, U32 (Info_Size (F, N)))
           and then Word_Bytes (B, Data_Offset_At, Data_Offset)
           and then (if Files (Data_Size) /= None then Dev_Bytes (Devs, Pool, Files (Data_Size), B, Data_Size_At)
                     else Word_Bytes (B, Data_Size_At, U32 (F.Info - Data_Offset))));
   end Write_Head;

   procedure Write_Header
     (File  : Rows.File_Row;
      Devs  : Deviation_Array;
      Pool  : Byte_Array;
      Files : File_Devs;
      F     : Frame;
      N     : Big;
      B     : in out Byte_Array;
      Pos   : out Big;
      Ok    : out Boolean)
   is
      Headed : Byte_Array (B'Range) with Ghost;
   begin
      Write_Head (File, Devs, Pool, Files, F, N, B, Pos, Ok);
      if not Ok or else Files (Data_Lead) = None then
         return;
      end if;
      Headed := B;
      Put_Dev (B, Pos, Devs, Pool, Files (Data_Lead), Ok);
      if Ok then
         Kept_Below (Headed, B, Data_Offset, Pos);
         Head_Below (File, Devs, Pool, Files, F, N, Headed, B);
      end if;
   end Write_Header;

   procedure Write_Info_Head
     (Devs  : Deviation_Array;
      Pool  : Byte_Array;
      Files : File_Devs;
      F     : Frame;
      N     : Big;
      B     : in out Byte_Array;
      Pos   : in out Big;
      Ok    : in out Boolean)
   is
      Before   : constant Byte_Array := B with Ghost;
      Copied   : Byte_Array (B'Range) with Ghost;
      Reserved : Byte_Array (B'Range) with Ghost;
   begin
      if Files (Header_Copy) /= None then
         pragma Assert (Dev_Len (Devs, Files (Header_Copy)) = Container.Header_Len);
         Put_Dev (B, Pos, Devs, Pool, Files (Header_Copy), Ok);
      else
         Put_Earlier (B, Pos, B'Length, 0, Container.Header_Len, Ok);
      end if;
      pragma Assert
        (if Ok then
           Pos = F.Info + Reserved_At and then Below (Before, B, F.Info)
           and then (if Files (Header_Copy) /= None then Dev_Bytes (Devs, Pool, Files (Header_Copy), B, F.Info)
                     else Fits (B'Length, F.Info, Container.Header_Len)
                       and then Same (B, F.Info, B, 0, Container.Header_Len)));
      if not Ok then
         return;
      end if;
      Copied := B;
      if Files (Reserved_Words) /= None then
         pragma Assert (Dev_Len (Devs, Files (Reserved_Words)) = Reserved_Len);
         Put_Dev (B, Pos, Devs, Pool, Files (Reserved_Words), Ok);
      else
         Put32 (B, Pos, B'Length, 0, Ok);
         Put32 (B, Pos, B'Length, 0, Ok);
         Put32 (B, Pos, B'Length, Reserved_Last_Value, Ok);
      end if;
      if not Ok then
         return;
      end if;
      Kept_Below (Copied, B, F.Info + Reserved_At, Pos);
      if Files (Header_Copy) /= None then
         Dev_Below (Devs, Pool, Files (Header_Copy), F.Info, F.Info + Reserved_At, Copied, B);
      end if;
      pragma Assert (if Ok then Pos = F.Info + Block_List_Rel_At and then Below (Before, B, F.Info));
      pragma Assert
        (if Ok then
           (if Files (Header_Copy) /= None then Dev_Bytes (Devs, Pool, Files (Header_Copy), B, F.Info)
            else Fits (B'Length, F.Info, Container.Header_Len)
              and then Same (B, F.Info, B, 0, Container.Header_Len)));
      pragma Assert
        (if Ok then
           Pos = F.Info + Block_List_Rel_At and then Below (Before, B, F.Info)
           and then (if Files (Header_Copy) /= None then Dev_Bytes (Devs, Pool, Files (Header_Copy), B, F.Info)
                     else Fits (B'Length, F.Info, Container.Header_Len)
                       and then Same (B, F.Info, B, 0, Container.Header_Len))
           and then (if Files (Reserved_Words) /= None
                     then Dev_Bytes (Devs, Pool, Files (Reserved_Words), B, F.Info + Reserved_At)
                     else Word_Bytes (B, F.Info + Reserved_At, 0)
                       and then Word_Bytes (B, F.Info + Reserved_At + Word, 0)
                       and then Word_Bytes (B, F.Info + Reserved_At + 2 * Word, Reserved_Last_Value)));
      Reserved := B;
      Put32 (B, Pos, B'Length, Block_List, Ok);
      pragma Assert (if Ok then Pos = F.Info + Name_Table_Rel_At);
      Put32 (B, Pos, B'Length, U32 (Names_Rel (F, N)), Ok);
      pragma Assert
        (if Ok then Pos = F.Info + Block_List and then Word_Bytes (B, F.Info + Name_Table_Rel_At, U32 (Names_Rel (F, N))));
      Put32 (B, Pos, B'Length, U32 ((F.Blocks - 1) mod 2 ** 32), Ok);
      if not Ok then
         return;
      end if;
      pragma Assert (Word_Bytes (B, F.Info + Name_Table_Rel_At, U32 (Names_Rel (F, N))));
      pragma Assert (Word_Bytes (B, F.Info + Block_List, U32 ((F.Blocks - 1) mod 2 ** 32)));
      Kept_Below (Reserved, B, F.Info + Block_List_Rel_At, Pos);
      if Files (Header_Copy) /= None then
         Dev_Below (Devs, Pool, Files (Header_Copy), F.Info, F.Info + Block_List_Rel_At, Reserved, B);
      end if;
      if Files (Reserved_Words) /= None then
         Dev_Below (Devs, Pool, Files (Reserved_Words), F.Info + Reserved_At, F.Info + Block_List_Rel_At, Reserved, B);
      end if;
   end Write_Info_Head;

   procedure Write_Entries
     (Sections : Section_Array; Firsts : U32_Array; F : Frame; B : in out Byte_Array; Pos : in out Big; Ok : in out Boolean)
   is
      Start  : Big with Ghost;
      Before : Byte_Array (B'Range) with Ghost;
   begin
      for Bk in 0 .. F.Blocks - 1 loop
         pragma Assert (Firsts (Bk) < Firsts (Bk + 1) and then Big (Firsts (Bk + 1)) <= Sections'Length);
         Start := Pos;
         Before := B;
         Put_Entry
           (B, Pos, Sections (Big (Firsts (Bk))).Tag, Firsts (Bk + 1) - Firsts (Bk) - 1,
            U32 (Desc_Rel (F) + Descriptor_Size * Big (Firsts (Bk)) - Block_List), Ok);
         exit when not Ok;
         Kept_Below (Before, B, Start, Pos);
         Entries_Below (Sections, Firsts, F, Bk, Before, B);
         Entries_Snoc (Sections, Firsts, F, Bk, B);
         pragma Loop_Invariant (Ok and then Pos = Entry_At (F, Bk + 1) and then Pos <= B'Length);
         pragma Loop_Invariant (Below (B'Loop_Entry, B, F.Info + Entries));
         pragma Loop_Invariant (Entries_Upto (Sections, Firsts, F, Bk + 1, B));
      end loop;
   end Write_Entries;

   procedure Write_Descriptors
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Word8    : U32_Array;
      Word16   : U32_Array;
      SR       : U32_Array;
      Offsets  : U32_Array;
      F        : Frame;
      B        : in out Byte_Array;
      Pos      : in out Big;
      Ok       : in out Boolean)
   is
      Start  : Big with Ghost;
      Before : Byte_Array (B'Range) with Ghost;
   begin
      for R in Sections'Range loop
         Start := Pos;
         Before := B;
         pragma Assert (Word8 (R) = None or else Dev_Len (Devs, Word8 (R)) = Word);
         pragma Assert (Word16 (R) = None or else Dev_Len (Devs, Word16 (R)) = Word);
         Put_Descriptor (B, Pos, Devs, Pool, U32'Mod (Sections (R).Id), Offsets (R), Word8 (R), SR (R), Word16 (R), Ok);
         exit when not Ok;
         Kept_Below (Before, B, Start, Pos);
         Descriptors_Below (Sections, Devs, Pool, Word8, Word16, SR, Offsets, F, R, Before, B);
         Descriptors_Snoc (Sections, Devs, Pool, Word8, Word16, SR, Offsets, F, R, B);
         pragma Loop_Invariant (Ok and then Pos = Desc_At (F, R + 1) and then Pos <= B'Length);
         pragma Loop_Invariant (Below (B'Loop_Entry, B, F.Info + Desc_Rel (F)));
         pragma Loop_Invariant (Descriptors_Upto (Sections, Devs, Pool, Word8, Word16, SR, Offsets, F, R + 1, B));
      end loop;
   end Write_Descriptors;

   procedure Write_Names
     (Sections : Section_Array;
      Pool     : Byte_Array;
      By_Name  : U32_Array;
      Offsets  : U32_Array;
      F        : Frame;
      B        : in out Byte_Array;
      Pos      : in out Big;
      Ok       : in out Boolean)
   is
      N      : constant Big := Sections'Length;
      R      : Big;
      Start  : Big with Ghost;
      Before : Byte_Array (B'Range) with Ghost;
   begin
      for K in 0 .. F.Named - 1 loop
         R := Big (By_Name (K));
         pragma Assert (Pos = Name_At (Sections, Offsets, F, R));
         Start := Pos;
         Before := B;
         Put_Name (B, Pos, Pool, Big (Sections (R).Name.First), Name_Len (Sections, R), Ok);
         exit when not Ok;
         Kept_Below (Before, B, Start, Pos);
         Names_Below (Sections, Pool, By_Name, Offsets, F, K, Start, Before, B);
         pragma Assert (Name_Image (Sections, Pool, Offsets, F, R, B));
         pragma Assert (Pos = F.Info + Names_Rel (F, N) + Next_Name (Sections, By_Name, Offsets, F.Named, F.Names_Len, K));
         pragma Loop_Invariant
           (Ok and then Pos = F.Info + Names_Rel (F, N) + Next_Name (Sections, By_Name, Offsets, F.Named, F.Names_Len, K)
            and then Pos <= B'Length);
         pragma Loop_Invariant (Below (B'Loop_Entry, B, F.Info + Names_Rel (F, N)));
         pragma Loop_Invariant (Names_Upto (Sections, Pool, By_Name, Offsets, F, K + 1, Pos, B));
      end loop;
   end Write_Names;

   procedure Write_Info
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Files    : File_Devs;
      Word8    : U32_Array;
      Word16   : U32_Array;
      SR       : U32_Array;
      By_Name  : U32_Array;
      Firsts   : U32_Array;
      Offsets  : U32_Array;
      F        : Frame;
      B        : in out Byte_Array;
      Pos      : in out Big;
      Ok       : in out Boolean)
   is
      N  : constant Big := Sections'Length;
      S0 : constant Byte_Array := B with Ghost;
      S1 : Byte_Array (B'Range) with Ghost;
      S2 : Byte_Array (B'Range) with Ghost;
      S3 : Byte_Array (B'Range) with Ghost;
      S4 : Byte_Array (B'Range) with Ghost;
   begin
      Write_Info_Head (Devs, Pool, Files, F, N, B, Pos, Ok);
      if not Ok then
         return;
      end if;
      S1 := B;
      Write_Entries (Sections, Firsts, F, B, Pos, Ok);
      if not Ok then
         return;
      end if;
      Info_Head_Below (Devs, Pool, Files, F, N, S1, B);
      Below_Join (S0, S1, B, F.Info, F.Info + Entries);
      S2 := B;
      Write_Descriptors (Sections, Devs, Pool, Word8, Word16, SR, Offsets, F, B, Pos, Ok);
      if not Ok then
         return;
      end if;
      Below_Less (S2, B, F.Info + Entries, F.Info + Desc_Rel (F));
      Info_Head_Below (Devs, Pool, Files, F, N, S2, B);
      Entries_Below (Sections, Firsts, F, F.Blocks, S2, B);
      Below_Join (S0, S2, B, F.Info, F.Info + Desc_Rel (F));
      S3 := B;
      Write_Names (Sections, Pool, By_Name, Offsets, F, B, Pos, Ok);
      if not Ok then
         return;
      end if;
      Below_Less (S3, B, F.Info + Entries, F.Info + Names_Rel (F, N));
      Info_Head_Below (Devs, Pool, Files, F, N, S3, B);
      Below_Less (S3, B, F.Info + Desc_Rel (F), F.Info + Names_Rel (F, N));
      Entries_Below (Sections, Firsts, F, F.Blocks, S3, B);
      Descriptors_Below (Sections, Devs, Pool, Word8, Word16, SR, Offsets, F, N, S3, B);
      Below_Join (S0, S3, B, F.Info, F.Info + Names_Rel (F, N));
      S4 := B;
      if Files (Trailing_Bytes) /= None then
         Put_Dev (B, Pos, Devs, Pool, Files (Trailing_Bytes), Ok);
      end if;
      if not Ok then
         return;
      end if;
      pragma Assert (Trailer_Image (Devs, Pool, Files, F, N, B));
      Kept_Below (S4, B, F.Info + Info_Size (F, N), Pos);
      Below_Less (S4, B, F.Info + Entries, F.Info + Info_Size (F, N));
      Info_Head_Below (Devs, Pool, Files, F, N, S4, B);
      Below_Less (S4, B, F.Info + Desc_Rel (F), F.Info + Info_Size (F, N));
      Entries_Below (Sections, Firsts, F, F.Blocks, S4, B);
      Below_Less (S4, B, F.Info + Names_Rel (F, N), F.Info + Info_Size (F, N));
      Descriptors_Below (Sections, Devs, Pool, Word8, Word16, SR, Offsets, F, N, S4, B);
      Names_Below (Sections, Pool, By_Name, Offsets, F, F.Named, F.Info + Info_Size (F, N), S4, B);
      Below_Join (S0, S4, B, F.Info, F.Info + Info_Size (F, N));
      Info_Pack (Sections, Devs, Pool, Files, Word8, Word16, SR, By_Name, Firsts, Offsets, F, F.Info + Info_Size (F, N), B);
   end Write_Info;

end Lw.Container_Write;
