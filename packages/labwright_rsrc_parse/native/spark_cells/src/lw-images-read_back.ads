package Lw.Images.Read_Back with
  Pure,
  Ghost,
  Always_Terminates
is

   procedure Lemma_Int_Read_Back (S : Store; Pool : Bytes; I : Position; B : Bytes; At_Offset : Offset) with
     Pre  =>
       Linked (S)
       and then Sound (S, Pool)
       and then I in S'Range
       and then Is_Int (S (I), Be32_Word)
       and then Encodes (S, Pool, I, B, At_Offset),
     Post => Octets.Fits (B, At_Offset, Word_Size) and then Get_Word (B, At_Offset) = S (I).A;

   procedure Lemma_Image_Values (S : Store; Pool : Bytes; R : Position; B : Bytes) with
     Pre  => Image_Encodes (S, Pool, R, B),
     Post =>
       Octets.Fits (B, Info_At (S, R), Entries_Rel)
       and then Get_Word (B, Info_Offset_At) = U32 (Info_At (S, R))
       and then Get_Word (B, File_Type_At) = S (Part (S, R, File_Type)).A
       and then Get_Word (B, Creator_At) = S (Part (S, R, Creator)).A
       and then Get_Word (B, Info_At (S, R) + Reserved_0_At) = S (Part (S, R, Reserved_0)).A
       and then Get_Word (B, Info_At (S, R) + Reserved_1_At) = S (Part (S, R, Reserved_1)).A
       and then Get_Word (B, Info_At (S, R) + Reserved_2_At) = S (Part (S, R, Reserved_2)).A;

   procedure Lemma_Block_Values (S : Store; Pool : Bytes; R : Position; B : Bytes; Bk : Offset) with
     Pre  => Image_Encodes (S, Pool, R, B) and then Bk in 0 .. Block_Count (S, R) - 1,
     Post =>
       Octets.Fits (B, Info_At (S, R) + Entry_Rel (Bk), Entry_Size)
       and then Get_Word (B, Info_At (S, R) + Entry_Rel (Bk)) = S (Block_Cell (S, R, Bk)).A
       and then Get_Word (B, Info_At (S, R) + Entry_Rel (Bk) + Entry_Count_At) = S (Block_Cell (S, R, Bk)).B - 1;

   procedure Lemma_Section_Values (S : Store; Pool : Bytes; R : Position; B : Bytes; K : Offset) with
     Pre  => Image_Encodes (S, Pool, R, B) and then K in 0 .. Section_Count (S, R) - 1,
     Post =>
       Octets.Fits (B, Info_At (S, R) + Descriptor_Rel (S, R, K), Descriptor_Size)
       and then Read_Descriptor (B, Info_At (S, R) + Descriptor_Rel (S, R, K)) = Descriptor_Of (S, R, K);

   procedure Lemma_Body_Values (S : Store; Pool : Bytes; R : Position; B : Bytes; K : Offset) with
     Pre  =>
       Image_Encodes (S, Pool, R, B)
       and then K in 0 .. Section_Count (S, R) - 1
       and then Kind_Of (S (Field (S, R, K, Content))) = Opaque,
     Post =>
       Header_Size + Offset (Descriptor_Of (S, R, K).Sec_Rel) + Word_Size + Count (S (Field (S, R, K, Content)))
       <= B'Length
       and then
         (for all T in 0 .. Count (S (Field (S, R, K, Content))) - 1 =>
            B (Header_Size + Offset (Descriptor_Of (S, R, K).Sec_Rel) + Word_Size + T)
            = Pool (First (S (Field (S, R, K, Content))) + T));

end Lw.Images.Read_Back;
