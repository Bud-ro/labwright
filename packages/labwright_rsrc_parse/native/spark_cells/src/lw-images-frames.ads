package Lw.Images.Frames with
  Pure,
  Ghost,
  Always_Terminates
is

   procedure Header (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes; At_Offset : Offset) with
     Pre  =>
       Shaped (S, R)
       and then Sound (S, Pool)
       and then Header_Image (S, Pool, R, X, At_Offset)
       and then Octets.Fits (X, At_Offset, Header_Size)
       and then X'Length = Y'Length
       and then Agree (X, Y, At_Offset, At_Offset + Header_Size),
     Post => Header_Image (S, Pool, R, Y, At_Offset);

   procedure Copy (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes) with
     Pre  =>
       Shaped (S, R)
       and then Sound (S, Pool)
       and then Copy_Image (S, Pool, R, X)
       and then Octets.Fits (X, Info_At (S, R), Header_Size)
       and then X'Length = Y'Length
       and then Agree (X, Y, Info_At (S, R), Info_At (S, R) + Header_Size),
     Post => Copy_Image (S, Pool, R, Y);

   procedure Sections (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes; Upto : Offset; Hi : Offset) with
     Pre  =>
       Shaped (S, R)
       and then Sound (S, Pool)
       and then Upto in 0 .. Section_Count (S, R)
       and then Hi <= X'Length
       and then X'Length = Y'Length
       and then
         (for all J in 0 .. Upto - 1 =>
            Section_Image (S, Pool, R, X, J)
            and then Header_Size <= Data_At (S, R, J)
            and then Data_At (S, R, J + 1) <= Hi)
       and then Agree (X, Y, Header_Size, Hi),
     Post => (for all J in 0 .. Upto - 1 => Section_Image (S, Pool, R, Y, J));

   procedure Info (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes) with
     Pre  =>
       Shaped (S, R)
       and then Sound (S, Pool)
       and then Info_Image (S, Pool, R, X)
       and then Octets.Fits (X, Info_At (S, R), Entries_Rel)
       and then X'Length = Y'Length
       and then Agree (X, Y, Info_At (S, R) + Header_Size, Info_At (S, R) + Entries_Rel),
     Post => Info_Image (S, Pool, R, Y);

   procedure Entries (S : Store; R : Position; X : Bytes; Y : Bytes; Upto : Offset) with
     Pre  =>
       Entries_Ready (S, R)
       and then Upto in 0 .. Block_Count (S, R)
       and then (for all Bk in 0 .. Upto - 1 => Entry_Image (S, R, X, Bk))
       and then X'Length = Y'Length
       and then Info_At (S, R) + Entry_Rel (Upto) <= X'Length
       and then Agree (X, Y, Info_At (S, R) + Entries_Rel, Info_At (S, R) + Entry_Rel (Upto)),
     Post => (for all Bk in 0 .. Upto - 1 => Entry_Image (S, R, Y, Bk));

   procedure Slots (S : Store; R : Position; X : Bytes; Y : Bytes; Upto : Offset) with
     Pre  =>
       Descriptors_Ready (S, R)
       and then Upto in 0 .. Section_Count (S, R)
       and then (for all K in 0 .. Upto - 1 => Slot_Image (S, R, X, K))
       and then X'Length = Y'Length
       and then Info_At (S, R) + Descriptor_Rel (S, R, Upto) <= X'Length
       and then
         Agree
           (X, Y, Info_At (S, R) + Descriptor_Rel (S, R, 0), Info_At (S, R) + Descriptor_Rel (S, R, Upto)),
     Post => (for all K in 0 .. Upto - 1 => Slot_Image (S, R, Y, K));

   procedure Names (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes; Upto : Offset; Hi : Offset) with
     Pre  =>
       Shaped (S, R)
       and then Sound (S, Pool)
       and then Upto in 0 .. Section_Count (S, R)
       and then (for all J in 0 .. Upto - 1 => Name_Image (S, Pool, R, X, J))
       and then (for all J in 0 .. Upto => Name_At (S, R, J) <= Name_At (S, R, Upto))
       and then Table_At (S, R) <= Hi
       and then Name_At (S, R, Upto) <= Hi - Table_At (S, R)
       and then Hi <= X'Length
       and then X'Length = Y'Length
       and then Agree (X, Y, Table_At (S, R), Hi),
     Post => (for all J in 0 .. Upto - 1 => Name_Image (S, Pool, R, Y, J));

   procedure Data_Area (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes) with
     Pre  =>
       Shaped (S, R)
       and then Sound (S, Pool)
       and then Data_Placed (S, R)
       and then Data_Image (S, Pool, R, X)
       and then Info_At (S, R) <= X'Length
       and then X'Length = Y'Length
       and then Agree (X, Y, Header_Size, Info_At (S, R)),
     Post => Data_Image (S, Pool, R, Y);

   procedure Entries_Area (S : Store; R : Position; X : Bytes; Y : Bytes) with
     Pre  =>
       Entries_Ready (S, R)
       and then Entries_Image (S, R, X)
       and then X'Length = Y'Length
       and then Info_At (S, R) + Descriptor_Rel (S, R, 0) <= X'Length
       and then Agree (X, Y, Info_At (S, R) + Entries_Rel, Info_At (S, R) + Descriptor_Rel (S, R, 0)),
     Post => Entries_Image (S, R, Y);

   procedure Descriptors_Area (S : Store; R : Position; X : Bytes; Y : Bytes) with
     Pre  =>
       Descriptors_Ready (S, R)
       and then Descriptors_Image (S, R, X)
       and then X'Length = Y'Length
       and then Info_At (S, R) + Table_Rel (S, R) <= X'Length
       and then Agree (X, Y, Info_At (S, R) + Descriptor_Rel (S, R, 0), Info_At (S, R) + Table_Rel (S, R)),
     Post => Descriptors_Image (S, R, Y);

   procedure Names_Area (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes) with
     Pre  =>
       Shaped (S, R)
       and then Sound (S, Pool)
       and then (for all J in 0 .. Section_Count (S, R) => Name_At (S, R, J) <= Name_At (S, R, Section_Count (S, R)))
       and then Names_Image (S, Pool, R, X)
       and then Names_End (S, R) <= X'Length
       and then Table_At (S, R) <= Names_End (S, R)
       and then Names_End (S, R) - Table_At (S, R) = Name_At (S, R, Section_Count (S, R))
       and then X'Length = Y'Length
       and then Agree (X, Y, Table_At (S, R), Names_End (S, R)),
     Post => Names_Image (S, Pool, R, Y);

   procedure Trailer_Area (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes) with
     Pre  =>
       Shaped (S, R)
       and then Sound (S, Pool)
       and then Data_Placed (S, R)
       and then Names_Placed (S, R)
       and then Trailer_Image (S, Pool, R, X)
       and then X'Length = Image_End (S, R)
       and then X'Length = Y'Length
       and then Agree (X, Y, Names_End (S, R), X'Length),
     Post => Trailer_Image (S, Pool, R, Y);

   procedure Bodies (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes) with
     Pre  =>
       Shaped (S, R)
       and then Sound (S, Pool)
       and then Data_Placed (S, R)
       and then Names_Placed (S, R)
       and then X'Length = Image_End (S, R)
       and then Data_Image (S, Pool, R, X)
       and then Names_Image (S, Pool, R, X)
       and then Trailer_Image (S, Pool, R, X)
       and then X'Length = Y'Length
       and then Agree (X, Y, Header_Size, Info_At (S, R))
       and then Agree (X, Y, Table_At (S, R), X'Length),
     Post => Data_Image (S, Pool, R, Y) and then Names_Image (S, Pool, R, Y) and then Trailer_Image (S, Pool, R, Y);

   procedure Table (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes) with
     Pre  =>
       Descriptors_Ready (S, R)
       and then Sound (S, Pool)
       and then Blocks_Placed (S, R)
       and then X'Length = Image_End (S, R)
       and then Info_Image (S, Pool, R, X)
       and then Entries_Image (S, R, X)
       and then Descriptors_Image (S, R, X)
       and then X'Length = Y'Length
       and then Agree (X, Y, Info_At (S, R) + Header_Size, Table_At (S, R)),
     Post => Info_Image (S, Pool, R, Y) and then Entries_Image (S, R, Y) and then Descriptors_Image (S, R, Y);

   procedure Whole (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes) with
     Pre  => Image_Encodes (S, Pool, R, X) and then X = Y,
     Post => Image_Encodes (S, Pool, R, Y);

end Lw.Images.Frames;
