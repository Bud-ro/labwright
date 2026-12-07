package body Lw.Container_Frames is

   procedure Below_Join (B1 : Byte_Array; B2 : Byte_Array; B3 : Byte_Array; P : Big; Q : Big) is null;

   procedure Below_Less (B1 : Byte_Array; B2 : Byte_Array; P : Big; Q : Big) is null;

   procedure Kept_Below (B1 : Byte_Array; B2 : Byte_Array; From : Big; To : Big) is null;

   procedure Word_Below (B1 : Byte_Array; B2 : Byte_Array; At_Offset : Big; Value : U32; P : Big) is null;

   procedure Dev_Below (Devs : Deviation_Array; Pool : Byte_Array; V : U32; At_Offset : Big; P : Big; B1 : Byte_Array; B2 : Byte_Array)
   is
      pragma Unreferenced (P, B1);
   begin
      pragma Assert
        (Same (B2, At_Offset, Pool, Big (Devs (Big (V)).Content.First), Big (Devs (Big (V)).Content.Len)));
   end Dev_Below;

   procedure Head_Below
     (File : Rows.File_Row; Devs : Deviation_Array; Pool : Byte_Array; Files : File_Devs; F : Frame; N : Big;
      B1   : Byte_Array; B2 : Byte_Array)
   is
      pragma Unreferenced (File, F, N, B1);
   begin
      pragma Assert (for all I in Magic'Range => B2 (I) = Magic (I));
      if Files (Data_Size) /= None then
         pragma Assert (Dev_Len (Devs, Files (Data_Size)) = Word);
         pragma Assert (Dev_Bytes (Devs, Pool, Files (Data_Size), B2, Data_Size_At));
      end if;
   end Head_Below;

   procedure Header_Below
     (File : Rows.File_Row; Devs : Deviation_Array; Pool : Byte_Array; Files : File_Devs; F : Frame; N : Big;
      B1   : Byte_Array; B2 : Byte_Array)
   is
      pragma Unreferenced (File, F, N, B1);
   begin
      pragma Assert (for all I in Magic'Range => B2 (I) = Magic (I));
      if Files (Data_Size) /= None then
         pragma Assert (Dev_Len (Devs, Files (Data_Size)) = Word);
         pragma Assert (Dev_Bytes (Devs, Pool, Files (Data_Size), B2, Data_Size_At));
      end if;
      if Files (Data_Lead) /= None then
         pragma Assert (Dev_Bytes (Devs, Pool, Files (Data_Lead), B2, Data_Offset));
      end if;
   end Header_Below;

   procedure Section_Below
     (Devs : Deviation_Array; Pool : Byte_Array; Gap : U32_Array; SR : U32_Array; Lens : U32_Array; R : Big; P : Big; B1 : Byte_Array;
      B2   : Byte_Array)
   is
      pragma Unreferenced (P, B1);
   begin
      pragma Assert (Word_Bytes (B2, Start_Of (SR, R), Lens (R)));
      if Gap (R) /= None then
         pragma Assert (Dev_Bytes (Devs, Pool, Gap (R), B2, End_Of (SR, Lens, R)));
      else
         pragma Assert (All_Zero (B2, End_Of (SR, Lens, R), Pad_Len (End_Of (SR, Lens, R))));
      end if;
   end Section_Below;

   procedure Data_Below
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Order    : U32_Array;
      Gap      : U32_Array;
      SR       : U32_Array;
      Lens     : U32_Array;
      K        : Big;
      P        : Big;
      B1       : Byte_Array;
      B2       : Byte_Array)
   is
      pragma Unreferenced (Sections);
   begin
      for J in 0 .. K - 1 loop
         Section_Below (Devs, Pool, Gap, SR, Lens, Big (Order (J)), P, B1, B2);
         pragma Loop_Invariant
           (for all I in 0 .. J => Section_Image (Devs, Pool, Gap, SR, Lens, Big (Order (I)), B2));
      end loop;
   end Data_Below;

   procedure Info_Head_Below
     (Devs : Deviation_Array; Pool : Byte_Array; Files : File_Devs; F : Frame; N : Big; B1 : Byte_Array; B2 : Byte_Array)
   is
      pragma Unreferenced (N);
   begin
      if Files (Header_Copy) /= None then
         pragma Assert (Dev_Len (Devs, Files (Header_Copy)) = Container.Header_Len);
         Dev_Below (Devs, Pool, Files (Header_Copy), F.Info, F.Info + Entries, B1, B2);
         pragma Assert (Dev_Bytes (Devs, Pool, Files (Header_Copy), B2, F.Info));
      else
         pragma Assert (Same (B2, F.Info, B2, 0, Container.Header_Len));
      end if;
      if Files (Reserved_Words) /= None then
         pragma Assert (Dev_Len (Devs, Files (Reserved_Words)) = Reserved_Len);
         Dev_Below (Devs, Pool, Files (Reserved_Words), F.Info + Reserved_At, F.Info + Entries, B1, B2);
         pragma Assert (Dev_Bytes (Devs, Pool, Files (Reserved_Words), B2, F.Info + Reserved_At));
      end if;
   end Info_Head_Below;

   procedure Entries_Below (Sections : Section_Array; Firsts : U32_Array; F : Frame; M : Big; B1 : Byte_Array; B2 : Byte_Array) is
   begin
      for Bk in 0 .. M - 1 loop
         pragma Assert (Firsts (Bk) < Firsts (Bk + 1) and then Big (Firsts (Bk + 1)) <= Sections'Length);
         pragma Assert (Entry_At (F, Bk) + Entry_Size <= Entry_At (F, M));
         Word_Below (B1, B2, Entry_At (F, Bk) + Entry_Tag, Sections (Big (Firsts (Bk))).Tag, Entry_At (F, M));
         Word_Below (B1, B2, Entry_At (F, Bk) + Entry_Count_Minus1, Firsts (Bk + 1) - Firsts (Bk) - 1, Entry_At (F, M));
         Word_Below
           (B1, B2, Entry_At (F, Bk) + Entry_Desc_Rel,
            U32 (Desc_Rel (F) + Descriptor_Size * Big (Firsts (Bk)) - Block_List), Entry_At (F, M));
         pragma Loop_Invariant (Entries_Upto (Sections, Firsts, F, Bk + 1, B2));
      end loop;
   end Entries_Below;

   procedure Entries_Snoc (Sections : Section_Array; Firsts : U32_Array; F : Frame; M : Big; B : Byte_Array) is null;

   procedure Descriptor_Below
     (Devs : Deviation_Array; Pool : Byte_Array; V : U32; At_Offset : Big; P : Big; B1 : Byte_Array; B2 : Byte_Array)
   is
   begin
      if V /= None then
         Dev_Below (Devs, Pool, V, At_Offset, P, B1, B2);
      else
         Word_Below (B1, B2, At_Offset, 0, P);
      end if;
   end Descriptor_Below;

   procedure Descriptors_Below
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Word8    : U32_Array;
      Word16   : U32_Array;
      SR       : U32_Array;
      Offsets  : U32_Array;
      F        : Frame;
      M        : Big;
      B1       : Byte_Array;
      B2       : Byte_Array)
   is
      P : constant Big := Desc_At (F, M);
   begin
      for R in 0 .. M - 1 loop
         pragma Assert (Desc_At (F, R) + Descriptor_Size <= P);
         pragma Assert (Word8 (R) = None or else Dev_Len (Devs, Word8 (R)) = Word);
         pragma Assert (Word16 (R) = None or else Dev_Len (Devs, Word16 (R)) = Word);
         Word_Below (B1, B2, Desc_At (F, R) + Descriptor_Id, U32'Mod (Sections (R).Id), P);
         Word_Below (B1, B2, Desc_At (F, R) + Descriptor_Name_Offset, Offsets (R), P);
         Descriptor_Below (Devs, Pool, Word8 (R), Desc_At (F, R) + Descriptor_Word8_At, P, B1, B2);
         Word_Below (B1, B2, Desc_At (F, R) + Descriptor_Sec_Rel, SR (R), P);
         Descriptor_Below (Devs, Pool, Word16 (R), Desc_At (F, R) + Descriptor_Word16_At, P, B1, B2);
         Descriptors_Snoc (Sections, Devs, Pool, Word8, Word16, SR, Offsets, F, R, B2);
         pragma Loop_Invariant (Descriptors_Upto (Sections, Devs, Pool, Word8, Word16, SR, Offsets, F, R + 1, B2));
      end loop;
   end Descriptors_Below;

   procedure Descriptors_Snoc
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Word8    : U32_Array;
      Word16   : U32_Array;
      SR       : U32_Array;
      Offsets  : U32_Array;
      F        : Frame;
      M        : Big;
      B        : Byte_Array)
   is null;

   procedure Name_Below
     (Sections : Section_Array; Pool : Byte_Array; Offsets : U32_Array; F : Frame; R : Big; P : Big; B1 : Byte_Array; B2 : Byte_Array)
   is
      pragma Unreferenced (P, B1);
   begin
      pragma Assert
        (Same (B2, Name_At (Sections, Offsets, F, R) + 1, Pool, Big (Sections (R).Name.First), Name_Len (Sections, R)));
   end Name_Below;

   procedure Names_Below
     (Sections : Section_Array;
      Pool     : Byte_Array;
      By_Name  : U32_Array;
      Offsets  : U32_Array;
      F        : Frame;
      M        : Big;
      P        : Big;
      B1       : Byte_Array;
      B2       : Byte_Array)
   is
   begin
      for K in 0 .. M - 1 loop
         Name_Below (Sections, Pool, Offsets, F, Big (By_Name (K)), P, B1, B2);
         pragma Loop_Invariant
           (for all J in 0 .. K => Name_Image (Sections, Pool, Offsets, F, Big (By_Name (J)), B2));
      end loop;
   end Names_Below;

   procedure Entries_Whole (Sections : Section_Array; Firsts : U32_Array; F : Frame; B : Byte_Array) is null;

   procedure Descriptors_Whole
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Word8    : U32_Array;
      Word16   : U32_Array;
      SR       : U32_Array;
      Offsets  : U32_Array;
      F        : Frame;
      B        : Byte_Array)
   is null;

   procedure Names_Whole
     (Sections : Section_Array; Pool : Byte_Array; By_Name : U32_Array; Offsets : U32_Array; F : Frame; P : Big; B : Byte_Array)
   is null;

   function Info_Parts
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
      B        : Byte_Array) return Boolean
   is
   begin
      return Info_Head_Image (Devs, Pool, Files, F, Sections'Length, B)
        and then Entries_Image (Sections, Firsts, F, B)
        and then Descriptors_Image (Sections, Devs, Pool, Word8, Word16, SR, Offsets, F, B)
        and then Names_Image (Sections, Pool, By_Name, Offsets, F, B)
        and then Trailer_Image (Devs, Pool, Files, F, Sections'Length, B);
   end Info_Parts;

   procedure Info_Pack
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
      P        : Big;
      B        : Byte_Array)
   is
      pragma Unreferenced (Files);
   begin
      Entries_Whole (Sections, Firsts, F, B);
      Descriptors_Whole (Sections, Devs, Pool, Word8, Word16, SR, Offsets, F, B);
      Names_Whole (Sections, Pool, By_Name, Offsets, F, P, B);
   end Info_Pack;

   procedure Encodes_Pack
     (File     : Rows.File_Row;
      Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Files    : File_Devs;
      Gap      : U32_Array;
      Word8    : U32_Array;
      Word16   : U32_Array;
      Order    : U32_Array;
      By_Name  : U32_Array;
      Firsts   : U32_Array;
      SR       : U32_Array;
      Lens     : U32_Array;
      Offsets  : U32_Array;
      F        : Frame;
      B        : Byte_Array)
   is null;

end Lw.Container_Frames;
