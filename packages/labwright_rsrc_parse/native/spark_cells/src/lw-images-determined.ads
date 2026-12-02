package Lw.Images.Determined with
  Pure,
  Ghost,
  Always_Terminates
is

   procedure Lemma_Image_Determined (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes) with
     Pre  => Image_Encodes (S, Pool, R, X) and then Image_Encodes (S, Pool, R, Y),
     Post => X = Y;

end Lw.Images.Determined;
